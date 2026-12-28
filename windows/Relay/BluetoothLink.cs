using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Advertisement;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Devices.Enumeration;
using Windows.Storage.Streams;
using Wheel.Core;

namespace WheelRelay;

sealed record Nearby(ulong Address, BluetoothAddressType AddressType, string Name)
{
    public override string ToString() => $"{Name} · {Address & 0xffff:X4}";
}

// Windows is the BLE central. The iPhone advertises in the foreground until subscribed.
sealed class BluetoothLink : IDisposable
{
    private readonly Engine engine;
    private readonly int epoch;
    private readonly BluetoothLEAdvertisementWatcher watcher = new()
    {
        ScanningMode=BluetoothLEScanningMode.Active
    };
    private readonly Action<string> status;
    private readonly Action<Nearby> found;
    private readonly CancellationTokenSource stopped = new();
    private readonly CancellationToken cancel;
    private BluetoothLEDevice? device;
    private GattDeviceService? service;
    private GattCharacteristic? input;
    private bool connected;
    private string peer = "BLE";
    public BluetoothLink(Engine engine, Action<Nearby> found, Action<string> status)
    {
        this.engine=engine;this.found=found; this.status=status;
        epoch=engine.Generation;
        cancel=stopped.Token;
    }

    public async Task Start()
    {
        var adapter=await BluetoothAdapter.GetDefaultAsync();
        cancel.ThrowIfCancellationRequested();
        if (adapter?.IsCentralRoleSupported!=true)
            throw new InvalidOperationException("当前蓝牙适配器不可用，请打开蓝牙或选择 Wi-Fi。");
        watcher.AdvertisementFilter.Advertisement.ServiceUuids.Add(Wire.Service);
        watcher.Received+=Discovered;
        watcher.Stopped+=WatcherStopped;
        watcher.Start();
    }
    void Discovered(BluetoothLEAdvertisementWatcher sender,BluetoothLEAdvertisementReceivedEventArgs data)
    {
        string name=data.Advertisement.LocalName;
        if(!cancel.IsCancellationRequested)
            found(new(data.BluetoothAddress,data.BluetoothAddressType,
                string.IsNullOrEmpty(name) ? "掌舵 iPhone" : name));
    }
    void WatcherStopped(BluetoothLEAdvertisementWatcher sender,BluetoothLEAdvertisementWatcherStoppedEventArgs args)
    {
        if(!cancel.IsCancellationRequested && args.Error!=BluetoothError.Success)
            status("蓝牙搜索中止 · "+args.Error);
    }
    public async Task Connect(Nearby target)
    {
        watcher.Stop();
        peer="BLE · "+target.Name;
        status("正在连接，请核对两端的蓝牙配对请求…");
        var phone=target.AddressType==BluetoothAddressType.Unspecified
            ? await BluetoothLEDevice.FromBluetoothAddressAsync(target.Address)
            : await BluetoothLEDevice.FromBluetoothAddressAsync(target.Address,target.AddressType);
        if (phone==null) throw new InvalidOperationException("未找到手机，请重新搜索。");
        if(cancel.IsCancellationRequested) {phone.Dispose();return;}
        device=phone;
        var pairing=phone.DeviceInformation.Pairing;
        if(!pairing.IsPaired && pairing.CanPair)
        {
            var result=await pairing.PairAsync(DevicePairingProtectionLevel.Encryption);
            cancel.ThrowIfCancellationRequested();
            if(result.Status is not (DevicePairingResultStatus.Paired or DevicePairingResultStatus.AlreadyPaired))
                throw new InvalidOperationException("系统配对未完成 · "+result.Status);
        }
        var resultServices=await phone.GetGattServicesForUuidAsync(Wire.Service,BluetoothCacheMode.Uncached);
        cancel.ThrowIfCancellationRequested();
        service=resultServices.Services.FirstOrDefault() ?? throw new InvalidOperationException("未发现掌舵服务，请保持 iPhone 配对界面在前台。");
        var chars=await service.GetCharacteristicsAsync(BluetoothCacheMode.Uncached);
        cancel.ThrowIfCancellationRequested();
        input=chars.Characteristics.FirstOrDefault(c=>c.Uuid==Wire.Controls);
        var feedback=chars.Characteristics.FirstOrDefault(c=>c.Uuid==Wire.Dashboard);
        if(input==null || feedback==null) throw new InvalidOperationException("蓝牙协议不匹配，请更新两端应用。");
        input.ProtectionLevel=GattProtectionLevel.EncryptionRequired;
        feedback.ProtectionLevel=GattProtectionLevel.EncryptionRequired;
        input.ValueChanged+=OnMessage;
        var subscribed=await input.WriteClientCharacteristicConfigurationDescriptorAsync(GattClientCharacteristicConfigurationDescriptorValue.Notify);
        cancel.ThrowIfCancellationRequested();
        if(subscribed!=GattCommunicationStatus.Success)
            throw new InvalidOperationException($"蓝牙订阅失败 · {subscribed}，请核对系统配对。");
        connected=true;
        device.ConnectionStatusChanged+=OnStatus;
        status("蓝牙服务已连接 · 请在 iPhone 校准并开始");
        _=SendDashboard(feedback);
    }
    private async Task SendDashboard(GattCharacteristic characteristic)
    {
        try
        {
            int failures=0;
            while (!cancel.IsCancellationRequested)
            {
                using var writer=new DataWriter();
                if(engine.Reply(epoch) is not { } reply) break;
                writer.WriteBytes(reply);
                var result=await characteristic.WriteValueAsync(writer.DetachBuffer(),GattWriteOption.WriteWithResponse);
                if (result!=GattCommunicationStatus.Success)
                {
                    if (++failures>=3) throw new InvalidOperationException("蓝牙回传中断 · "+result);
                }
                else failures=0;
                await Task.Delay(45,cancel);
            }
        }
        catch(Exception e)
        {
            if(!cancel.IsCancellationRequested)
            {
                engine.EmergencyStop(epoch);
                status("请重新搜索 · "+e.Message);
            }
        }
    }
    void OnMessage(GattCharacteristic sender,GattValueChangedEventArgs args)
    {
        if(cancel.IsCancellationRequested || args.CharacteristicValue.Length!=Wire.Length) return;
        using var reader=DataReader.FromBuffer(args.CharacteristicValue);
        var data=new byte[Wire.Length];
        reader.ReadBytes(data);
        engine.Receive(epoch,peer,data);
    }
    void OnStatus(BluetoothLEDevice sender,object args)
    {
        if (connected && !cancel.IsCancellationRequested && sender.ConnectionStatus==BluetoothConnectionStatus.Disconnected)
        {
            engine.EmergencyStop(epoch);
            status("蓝牙已断开，请重新搜索");
        }
    }
    public void Dispose()
    {
        if(cancel.IsCancellationRequested) return;
        stopped.Cancel();
        watcher.Received-=Discovered; watcher.Stopped-=WatcherStopped;
        if(watcher.Status==BluetoothLEAdvertisementWatcherStatus.Started) watcher.Stop();
        if(input!=null) input.ValueChanged-=OnMessage;
        if(device!=null) device.ConnectionStatusChanged-=OnStatus;
        service?.Dispose(); device?.Dispose();stopped.Dispose();
    }
}
