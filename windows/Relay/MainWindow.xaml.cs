using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;
using QRCoder;
using Wheel.Core;

namespace WheelRelay;

public partial class MainWindow : Window
{
    private readonly Engine engine=new();
    private readonly DispatcherTimer redraw=new(){Interval=TimeSpan.FromMilliseconds(70)};
    private LanLink? lan;
    private BluetoothLink? ble;
    private bool enabled, configuring, closed;
    private long previous, count;
    private int frequency;
    private sealed record Adapter(IPAddress IP,string Name)
    {
        public override string ToString()=>$"{IP}   ·   {Name}";
    }
    public MainWindow(bool preview=false)
    {
        InitializeComponent();
        Closed+=(_,_)=>{closed=true; redraw.Stop(); ResetLinks(); engine.Dispose();};
        if(preview)
        {
            Mode(false);
            configuring=true;
            Network.Items.Add(new Adapter(IPAddress.Parse("192.168.1.100"),"Wi-Fi"));
            Network.SelectedIndex=0;
            QR.Source=RenderCode("OFFLINE|192.168.1.100|00000000000000000000000000000000");
            Address.Text="192.168.1.100"; Hint.Text="在手机上打开掌舵，选择 Wi-Fi 扫描配对码。";
            return;
        }
        redraw.Tick+=(_,_)=>Draw();
        redraw.Start();
        Wifi(this,new RoutedEventArgs());
    }
    private void Mode(bool bluetooth)
    {
        BleBox.Visibility=bluetooth?Visibility.Visible:Visibility.Collapsed;
        WifiBox.Visibility=bluetooth?Visibility.Collapsed:Visibility.Visible;
        var chosen=(Brush)FindResource("Mint");
        var accent=new SolidColorBrush(Color.FromRgb(7,42,44));
        var dim=new SolidColorBrush(Color.FromRgb(36,59,72));
        WifiButton.Background=bluetooth ? dim:chosen;
        WifiButton.Foreground=bluetooth ? Brushes.White:accent;
        BleButton.Background=bluetooth ? chosen:dim;
        BleButton.Foreground=bluetooth ? accent:Brushes.White;
    }
    private void ResetLinks()
    {
        engine.Disconnect();
        lan?.Dispose();lan=null;
        ble?.Dispose();ble=null;
        Phones.Items.Clear();
        QR.Source=null;
    }
    private void Wifi(object sender,RoutedEventArgs args)
    {
        ResetLinks();
        Mode(false);
        configuring=true;
        Network.Items.Clear();
        try
        {
            var entries=NetworkInterface.GetAllNetworkInterfaces()
                .Where(n=>n.OperationalStatus==OperationalStatus.Up && n.NetworkInterfaceType!=NetworkInterfaceType.Loopback)
                .OrderByDescending(n=>n.GetIPProperties().GatewayAddresses.Count>0)
                .SelectMany(n=>n.GetIPProperties().UnicastAddresses
                    .Where(ip=>ip.Address.AddressFamily==AddressFamily.InterNetwork && !ip.Address.ToString().StartsWith("169.254."))
                    .Select(ip=>new Adapter(ip.Address,n.Name)));
            foreach(var a in entries) Network.Items.Add(a);
        }
        catch(NetworkInformationException e){Hint.Text=e.Message;}
        configuring=false;
        if(Network.Items.Count!=0) Network.SelectedIndex=0;
        else {Address.Text="未找到可用网络";Hint.Text="请接入本地网络或切换至蓝牙。";}
    }
    private void RefreshNetwork(object sender,RoutedEventArgs e)=>Wifi(sender,e);
    static BitmapImage RenderCode(string payload)
    {
        using var qr=QRCodeGenerator.GenerateQrCode(payload,QRCodeGenerator.ECCLevel.M);
        using var image=new PngByteQRCode(qr);
        using var stream=new MemoryStream(image.GetGraphic(6));
        var source=new BitmapImage();
        source.BeginInit();source.StreamSource=stream;source.CacheOption=BitmapCacheOption.OnLoad;source.EndInit();
        source.Freeze();return source;
    }
    private void InterfaceChanged(object sender,SelectionChangedEventArgs e)
    {
        if(configuring || Network.SelectedItem is not Adapter selected) return;
        ResetLinks();
        try
        {
            int epoch=engine.Generation;
            lan=new LanLink(selected.IP,engine,msg=>Post(epoch,()=>Hint.Text=msg));
            Address.Text=selected.IP.ToString();
            QR.Source=RenderCode(lan.Payload);
            Hint.Text="两端连接同一局域网，用掌舵 App 扫码。请勿分享二维码，刷新后旧码失效。";
        }
        catch(Exception ex) { Address.Text="监听失败"; Hint.Text=ex.Message; }
    }
    void Post(int epoch,Action action)
    {
        Dispatcher.InvokeAsync(()=>{if(!closed && engine.Generation==epoch) action();});
    }
    private void ShowCode(object sender,RoutedEventArgs e)
    {
        if(lan==null) return;
        MessageBox.Show(this,$"地址  {Address.Text}\n\n配对码（有效至刷新或退出）\n{lan.Code[..16]}\n{lan.Code[16..]}",
            "手动配对",MessageBoxButton.OK,MessageBoxImage.Information);
    }
    private async void Bluetooth(object sender,RoutedEventArgs e)
    {
        ResetLinks();
        Mode(true);
        int epoch=engine.Generation;
        ConnectButton.IsEnabled=true;
        Hint.Text="正在搜索附近的 iPhone…";
        try
        {
            ble=new BluetoothLink(engine,p=>Post(epoch,()=>{
                if(Phones.Items.Cast<Nearby>().All(x=>x.Address!=p.Address))
                {
                    Phones.Items.Add(p);
                    if(Phones.SelectedIndex<0)Phones.SelectedIndex=0;
                }
            }), msg=>Post(epoch,()=>Hint.Text=msg));
            await ble.Start();
        }
        catch(Exception ex) {if (epoch==engine.Generation) Hint.Text=ex.Message;}
    }
    private async void Connect(object sender,RoutedEventArgs e)
    {
        if (ble==null || Phones.SelectedItem is not Nearby target) {Hint.Text="请先选择附近的手机。";return;}
        int epoch=engine.Generation;
        ConnectButton.IsEnabled=false;
        try { await ble.Connect(target); }
        catch(Exception ex) {if(epoch==engine.Generation) Hint.Text=ex.Message+" 请重新搜索。";}
    }
    private void TogglePower(object sender,RoutedEventArgs e)
    {
        if(enabled) engine.Release();
        else {engine.Enable();}
        Draw();
    }
    private void StopDriving(object sender,RoutedEventArgs e) {engine.EmergencyStop(); Draw();}
    private void OnKey(object sender,KeyEventArgs e)
    {
        if(e.Key==Key.Escape) {engine.EmergencyStop();e.Handled=true;}
    }
    private void Draw()
    {
        var a=engine.Inspect();
        long now=Environment.TickCount64;
        if(now-previous>=1000)
        {
            frequency=(int)Math.Max(0,(a.Packets-count)*1000/Math.Max(1,now-previous));
            previous=now;count=a.Packets;
        }
        enabled=a.Ready;
        Driver.Text=a.Device;
        Power.Content=enabled?"释放设备":"启用 vJoy";
        State.Text=a.Driving?"驾驶中":a.Peer==null?"等待连接":enabled?"已连接 · 待校准":"已连接 · 请启用 vJoy";
        var f=a.Driving?a.Frame:default;
        double steer=Math.Clamp(f.Steering/32767.0,-1,1);
        Rotation.Angle=steer*120;
        Turn.Text=steer.ToString("+0%;-0%;0%");
        Brake.Value=f.Brake;Gas.Value=f.Throttle;
        BrakeValue.Text=(f.Brake/255.0).ToString("0%");
        GasValue.Text=(f.Throttle/255.0).ToString("0%");
        var t=a.Truck;
        Speed.Text=t.Live?$"{t.SpeedTenths/10.0:F0} km/h":"— km/h";
        Gear.Text=t.Live?t.Gear switch {0=>"N", <0=>"R"+(-t.Gear),_=>"D"+t.Gear}:"—";
        string[] labels=["左转","右转","双闪","远光","驻车","近光","巡航"];
        Signals.Text=t.Live?"遥测在线  "+string.Join("  ",labels.Where((_,i)=>(t.Lamps&(1<<i))!=0)):"遥测未连接或已暂停";
        var active=Enumerable.Range(1,31).Where(i=>(f.Buttons&(1u<<(i-1)))!=0);
        Controls.Text=$"视角  {f.Pan} / {f.Tilt}    ·    按键  "+(f.Buttons==0?"—":string.Join(", ",active));
        Stats.Text=a.Peer==null?"尚未接收数据":$"{a.Peer}   ·   {frequency} Hz   ·   跳帧 {a.Skips}";
    }
    private void Joystick(object sender,RoutedEventArgs e)
    {
        try { Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"control.exe"),"joy.cpl"){UseShellExecute=true}); }
        catch (Exception ex) {Hint.Text=ex.Message;}
    }
    private void Install(object sender,RoutedEventArgs e)
    {
        try
        {
            if(Process.GetProcessesByName("eurotrucks2").Length>0)
                throw new InvalidOperationException("请先退出欧卡再安装插件。");
            const string file="WheelTelemetry.dll";
            string root=AppContext.BaseDirectory;
            var dll=new[]{Path.Combine(root,file),Path.GetFullPath(Path.Combine(root,"..","plugin",file))}
                .FirstOrDefault(File.Exists);
            if(dll==null) throw new FileNotFoundException("找不到配套的 WheelTelemetry.dll，请完整解压 Windows 安装包。");
            var pick=new OpenFileDialog{Title="选择欧卡安装目录下 bin\\win_x64\\eurotrucks2.exe",Filter="Euro Truck Simulator 2|eurotrucks2.exe"};
            if(pick.ShowDialog(this)!=true) return;
            var folder=new DirectoryInfo(Path.GetDirectoryName(pick.FileName)!);
            if(!string.Equals(folder.Name,"win_x64",StringComparison.OrdinalIgnoreCase) ||
                !string.Equals(Path.GetFileName(pick.FileName),"eurotrucks2.exe",StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("请选择 bin\\win_x64 下的 eurotrucks2.exe。");
            var target=Path.Combine(folder.FullName,"plugins",file);
            bool replace=File.Exists(target);
            if(MessageBox.Show(this,$"将{(replace?"备份并更新":"安装")}遥测插件到\n{target}\n\n请确认文件来自信任的构建。","安装遥测",MessageBoxButton.OKCancel)!=MessageBoxResult.OK) return;
            Directory.CreateDirectory(Path.GetDirectoryName(target)!);
            if(replace) File.Copy(target,target+"."+DateTime.UtcNow.ToString("yyyyMMddHHmmss")+".bak");
            File.Copy(dll,target,true);
            Hint.Text="插件已安装。启动欧卡并进入驾驶室后检查仪表。";
        }
        catch(Exception ex){MessageBox.Show(this,ex.Message,"安装提示");}
    }
}
