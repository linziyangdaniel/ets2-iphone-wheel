using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using Microsoft.UI.Composition.SystemBackdrops;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using QRCoder;
using Wheel.Core;
using Windows.Graphics;
using Windows.System;
using WinRT.Interop;

namespace WheelRelay;

public sealed partial class MainWindow : Window
{
    private readonly Engine engine=new();
    private readonly DispatcherTimer redraw=new(){Interval=TimeSpan.FromMilliseconds(70)};
    private readonly List<IPAddress> adapters=[];
    private readonly List<Nearby> phones=[];
    private LanLink? lan;
    private BluetoothLink? ble;
    private bool enabled, configuring, closed;
    private long previous, count;
    private int frequency;
    private readonly bool checkMode;

    [DllImport("user32.dll")]
    static extern uint GetDpiForWindow(nint hwnd);

    public MainWindow(bool preview=false)
    {
        checkMode=preview;
        InitializeComponent();
        ExtendsContentIntoTitleBar=true;
        SetTitleBar(DragArea);
        AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory,"Wheel.ico"));
        Brand.Source=new BitmapImage(new Uri(Path.Combine(AppContext.BaseDirectory,"Brand.png")));
        var area=DisplayArea.GetFromWindowId(AppWindow.Id,DisplayAreaFallback.Primary).WorkArea;
        double scale=GetDpiForWindow(WindowNative.GetWindowHandle(this))/96.0;
        int width=Math.Min((int)(1024*scale),area.Width), height=Math.Min((int)(768*scale),area.Height);
        if(checkMode)
        {
            AppWindow.IsShownInSwitchers=false;
            AppWindow.MoveAndResize(new RectInt32(-32000,-32000,(int)(1024*scale),(int)(768*scale)));
        }
        else
        {
            AppWindow.MoveAndResize(new RectInt32(area.X+(area.Width-width)/2,area.Y+(area.Height-height)/2,width,height));
            if (MicaController.IsSupported()) SystemBackdrop=new MicaBackdrop();
        }
        ConfigureAppearance();
        Root.AddHandler(UIElement.KeyDownEvent,new KeyEventHandler(OnKey),true);
        Root.Loaded+=Start;
        Closed+=(_,_)=>{
            closed=true;
            systemColors.ColorValuesChanged-=ColorsChanged;
            redraw.Stop();
            ResetLinks();
            engine.Dispose();
        };
    }

    private void Start(object sender,RoutedEventArgs args)
    {
        Root.Loaded-=Start;
        if(checkMode) {CheckWindow();return;}
        redraw.Tick+=(_,_)=>Draw();
        redraw.Start();
        Wifi(sender,args);
    }

    private void CardsSizeChanged(object sender,SizeChangedEventArgs args)
    {
        double w=args.NewSize.Width;
        bool stack=w<790, wrap=w<640, narrow=w<420;
        PairColumn.Width=new GridLength(stack ? 1:0.89,GridUnitType.Star);
        ReadoutColumn.Width=stack ? new GridLength(0):new GridLength(1.11,GridUnitType.Star);
        Cards.ColumnSpacing=stack ? 0:18;
        Cards.RowSpacing=stack ? 18:0;
        Grid.SetColumn(DrivingCard,stack?0:1);
        Grid.SetRow(DrivingCard,stack?1:0);
        Grid.SetColumn(Commands,wrap?0:1);
        Grid.SetRow(Commands,wrap?1:0);
        Header.RowSpacing=wrap?14:0;
        EscapeHint.Visibility=AppearanceLabel.Visibility=stack?Visibility.Collapsed:Visibility.Visible;
        ToolsLabel.Visibility=stack?Visibility.Collapsed:Visibility.Visible;
        Tools.HorizontalAlignment=stack ? HorizontalAlignment.Center:HorizontalAlignment.Right;
        Tools.Orientation=narrow?Orientation.Vertical:Orientation.Horizontal;
        Commands.Orientation=w<320?Orientation.Vertical:Orientation.Horizontal;
        PairingCard.Padding=DrivingCard.Padding=new Thickness(narrow?12:22);
    }

    private void Mode(bool bluetooth)
    {
        BleBox.Visibility=bluetooth?Visibility.Visible:Visibility.Collapsed;
        WifiBox.Visibility=bluetooth?Visibility.Collapsed:Visibility.Visible;
        WifiButton.IsChecked=!bluetooth;
        BleButton.IsChecked=bluetooth;
    }
    private void ResetLinks()
    {
        engine.Disconnect();
        lan?.Dispose();lan=null;
        ble?.Dispose();ble=null;
        phones.Clear();
        Phones.Items.Clear();
        QR.Source=null;
    }
    private void Wifi(object sender,RoutedEventArgs args)
    {
        ResetLinks();
        Mode(false);
        configuring=true;
        adapters.Clear();
        Network.Items.Clear();
        try
        {
            var entries=NetworkInterface.GetAllNetworkInterfaces()
                .Where(n=>n.OperationalStatus==OperationalStatus.Up && n.NetworkInterfaceType!=NetworkInterfaceType.Loopback)
                .OrderByDescending(n=>n.GetIPProperties().GatewayAddresses.Count>0)
                .SelectMany(n=>n.GetIPProperties().UnicastAddresses
                    .Where(ip=>ip.Address.AddressFamily==AddressFamily.InterNetwork && !ip.Address.ToString().StartsWith("169.254."))
                    .Select(ip=>(IP:ip.Address,n.Name)));
            foreach(var a in entries)
            {
                adapters.Add(a.IP);
                Network.Items.Add($"{a.IP}   ·   {a.Name}");
            }
        }
        catch(NetworkInformationException e){Hint.Text=e.Message;}
        configuring=false;
        if(Network.Items.Count!=0) Network.SelectedIndex=0;
        else {Address.Text="未找到可用网络";Hint.Text="请接入本地网络或切换至蓝牙。";}
    }
    private void RefreshNetwork(object sender,RoutedEventArgs e)
    {
        if(BleBox.Visibility==Visibility.Visible) Bluetooth(sender,e);
        else Wifi(sender,e);
    }
    static BitmapImage RenderCode(string payload)
    {
        using var qr=QRCodeGenerator.GenerateQrCode(payload,QRCodeGenerator.ECCLevel.M);
        using var image=new PngByteQRCode(qr);
        using var stream=new MemoryStream(image.GetGraphic(6));
        var source=new BitmapImage();
        using var input=stream.AsRandomAccessStream();
        source.SetSource(input);
        return source;
    }
    private void InterfaceChanged(object sender,SelectionChangedEventArgs e)
    {
        if(configuring || Network.SelectedIndex<0 || Network.SelectedIndex>=adapters.Count) return;
        var selected=adapters[Network.SelectedIndex];
        ResetLinks();
        try
        {
            int epoch=engine.Generation;
            lan=new LanLink(selected,engine,msg=>Post(epoch,()=>Hint.Text=msg));
            Address.Text=selected.ToString();
            QR.Source=RenderCode(lan.Payload);
            Hint.Text="两端连接同一局域网，用掌舵 App 扫码。请勿分享二维码，刷新后旧码失效。";
        }
        catch(Exception ex) { Address.Text="监听失败"; Hint.Text=ex.Message; }
    }
    void Post(int epoch,Action action)
    {
        DispatcherQueue.TryEnqueue(()=>{if(!closed && engine.Generation==epoch) action();});
    }
    private async Task<ContentDialogResult> Prompt(string title,object message,string? confirm=null)
    {
        var dialog=new ContentDialog
        {
            XamlRoot=Root.XamlRoot, RequestedTheme=Root.ActualTheme,
            Title=title, Content=message, PrimaryButtonText=confirm??"",
            CloseButtonText=confirm==null?"关闭":"取消"
        };
        return await dialog.ShowAsync();
    }

    private async void ShowCode(object sender,RoutedEventArgs e)
    {
        if(lan==null) return;
        string code=lan.Code;
        await Prompt("手动配对",new TextBlock {
            Text=$"地址   {Address.Text}\n\n配对码（刷新或退出后失效）\n{code[..16]}\n{code[16..]}",
            TextWrapping=TextWrapping.Wrap, IsTextSelectionEnabled=true
        });
    }

    private async void ShowGuide(object sender,RoutedEventArgs e)
    {
        await Prompt("欧卡按键说明",
            "在 vJoy 中启用 X、Y、Z、Rx、Ry 和 32 个按钮。在欧卡的控制设置中依次绑定转向、油门、刹车、水平与垂直视角。按键 32 留给视角回正。\n\n"+
            "Enter 用于互动。驾驶舱视角按小键盘排列。\n7 左前　8 中间　9 右前\n4 左侧　5 正前　6 右侧\n\n"+
            "启用 vJoy 并在手机上校准后，切回欧卡窗口使用。改过键位时请在游戏中核对绑定。切出欧卡会释放键盘按键。");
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
                if(phones.All(x=>x.Address!=p.Address))
                {
                    phones.Add(p);
                    Phones.Items.Add(p.ToString());
                    if(Phones.SelectedIndex<0)Phones.SelectedIndex=0;
                }
            }), msg=>Post(epoch,()=>Hint.Text=msg));
            await ble.Start();
        }
        catch(Exception ex) {if (epoch==engine.Generation) Hint.Text=ex.Message;}
    }
    private async void Connect(object sender,RoutedEventArgs e)
    {
        if (ble==null || Phones.SelectedIndex<0 || Phones.SelectedIndex>=phones.Count) {Hint.Text="请先选择附近的手机。";return;}
        int epoch=engine.Generation;
        ConnectButton.IsEnabled=false;
        try { await ble.Connect(phones[Phones.SelectedIndex]); }
        catch(Exception ex) {if(epoch==engine.Generation) Hint.Text=ex.Message+" 请重新搜索。";}
    }
    private void TogglePower(object sender,RoutedEventArgs e)
    {
        if(enabled) engine.Release();
        else {engine.Enable();}
        Draw();
    }
    private void StopDriving(object sender,RoutedEventArgs e) {engine.EmergencyStop(); Draw();}
    private void OnKey(object sender,KeyRoutedEventArgs e)
    {
        if(e.Key==VirtualKey.Escape) {engine.EmergencyStop();e.Handled=true;}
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
        DriverLabel.Text=a.Device;
        LinkDot.Opacity=a.Peer==null ? .38:1;
        PowerLabel.Text=enabled?"释放设备":"启用 vJoy";
        State.Text=a.Driving?"驾驶中":a.Peer==null?"等待连接":enabled?"已连接 · 待校准":"已连接 · 请启用 vJoy";
        var f=a.Driving?a.Frame:default;
        double steer=Math.Clamp(f.Steering/32767.0,-1,1);
        Rotation.Angle=steer*120;
        Turn.Text=steer.ToString("+0%;-0%;0%");
        BrakeBar.Height=120.0*f.Brake/255;
        GasBar.Height=120.0*f.Throttle/255;
        BrakeValue.Text=(f.Brake/255.0).ToString("0%");
        GasValue.Text=(f.Throttle/255.0).ToString("0%");
        var t=a.Truck;
        Speed.Text=t.Live?$"{t.SpeedTenths/10.0:F0}":"—";
        Gear.Text=t.Live?t.Gear switch {0=>"N", <0=>"R"+(-t.Gear),_=>"D"+t.Gear}:"—";
        string[] labels=["左转","右转","双闪","远光","驻车","近光","巡航"];
        var lights=string.Join("  ·  ",labels.Where((_,i)=>(t.Lamps&(1<<i))!=0));
        TelemetryState.Text=t.Live?"遥测在线":"等待遥测";
        Signals.Text=t.Live ? (lights.Length>0?lights:"灯光和巡航均未开启"):"进入驾驶室后显示灯光和巡航状态";
        var view=f.Keys.View switch {
            CabView.Left=>"Num 4",CabView.Ahead=>"Num 5",CabView.Right=>"Num 6",
            CabView.LeftFront=>"Num 7",CabView.Middle=>"Num 8",CabView.RightFront=>"Num 9",_=>""
        };
        KeyStatus.Text=a.KeyBlocked?"请切回欧卡前台，松开后再次按键":
            f.Keys==default?"Enter 和小键盘视角仅在欧卡前台生效":("键盘  "+(f.Keys.Enter?"Enter   ":"")+view);
        var active=Enumerable.Range(1,31).Where(i=>(f.Buttons&(1u<<(i-1)))!=0);
        Controls.Text=$"视角  {f.Pan} / {f.Tilt}    ·    按键  "+(f.Buttons==0?"—":string.Join(", ",active));
        Stats.Text=a.Peer==null?"尚未接收数据":$"{a.Peer}   ·   {frequency} Hz   ·   跳帧 {a.Skips}";
    }
    private void Joystick(object sender,RoutedEventArgs e)
    {
        try { Process.Start(new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"control.exe"),"joy.cpl"){UseShellExecute=true}); }
        catch (Exception ex) {Hint.Text=ex.Message;}
    }
    private async void Install(object sender,RoutedEventArgs e)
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
            var pick=new Windows.Storage.Pickers.FileOpenPicker();
            InitializeWithWindow.Initialize(pick,WindowNative.GetWindowHandle(this));
            pick.FileTypeFilter.Add(".exe");
            pick.CommitButtonText="选择 eurotrucks2.exe";
            var selected=await pick.PickSingleFileAsync();
            if(selected==null || closed) return;
            var folder=new DirectoryInfo(Path.GetDirectoryName(selected.Path)!);
            if(!string.Equals(folder.Name,"win_x64",StringComparison.OrdinalIgnoreCase) ||
                !string.Equals(Path.GetFileName(selected.Path),"eurotrucks2.exe",StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("请选择 bin\\win_x64 下的 eurotrucks2.exe。");
            var target=Path.Combine(folder.FullName,"plugins",file);
            bool replace=File.Exists(target);
            if(await Prompt("安装遥测",$"将{(replace?"备份并更新":"安装")}遥测插件到\n{target}\n\n请确认文件来自信任的构建。","继续")!=ContentDialogResult.Primary) return;
            if(Process.GetProcessesByName("eurotrucks2").Length>0)
                throw new InvalidOperationException("欧卡正在运行，请退出后重试。");
            Directory.CreateDirectory(Path.GetDirectoryName(target)!);
            if(replace) File.Copy(target,target+"."+DateTime.UtcNow.ToString("yyyyMMddHHmmss")+".bak");
            File.Copy(dll,target,true);
            Hint.Text="插件已安装。启动欧卡并进入驾驶室后检查仪表。";
        }
        catch(Exception ex){if(!closed) await Prompt("安装提示",ex.Message);}
    }
}
