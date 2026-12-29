using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Graphics.Imaging;
using Windows.Storage.Streams;
using System.Net;
using System.Net.Sockets;
using System.Buffers.Binary;
using Wheel.Core;

namespace WheelRelay;

public sealed partial class MainWindow
{
    // --check uses loopback and ephemeral ports only. No phone, vJoy
    // acquisition, physical keyboard event, or system setting is required.
    private async void CheckWindow()
    {
        try
        {
            await CheckWifi();
            CheckProfiles();
            for(int theme=1;theme<=2;theme++)
            {
                string hex=theme==1?"008272":"7AC9FA";
                ApplyAppearance(new(theme,hex));
                await Task.Delay(250);
                Root.UpdateLayout();
                if(Root.ActualWidth<900 || Root.ActualHeight<600 ||
                    Network.SelectedItem?.ToString()?.Contains("127.0.0.1")!=true ||
                    QR.ActualWidth<150 || DrivingCard.ActualWidth<350 ||
                    Root.ActualTheme!=(theme==1 ? ElementTheme.Light:ElementTheme.Dark) ||
                    AppearanceSettings.Encode(Brush("Accent").Color)!=hex)
                    throw new InvalidOperationException($"WinUI layout/theme check failed {Root.ActualWidth} x {Root.ActualHeight}, {Root.ActualTheme}.");
                await Capture(theme==1?"Wheel-preview.png":"Wheel-dark.png");
            }
            var before=current;
            await AppearanceDialog();
            if(before!=current) throw new InvalidOperationException("Cancel did not restore the previous palette.");
            await CheckResizing();
            await CheckLogo();
            ResetLinks();
            Mode(true);
            if(BleBox.Visibility!=Visibility.Visible || WifiBox.Visibility==Visibility.Visible)
                throw new InvalidOperationException("Bluetooth panel did not open.");
            Root.Width=550;
            await Task.Delay(150);
            Root.UpdateLayout();
            if(Grid.GetRow(DrivingCard)!=1 || Grid.GetColumn(DrivingCard)!=0 ||
               Grid.GetRow(Commands)!=1 || DrivingCard.ActualWidth<400)
                throw new InvalidOperationException("Narrow window was not stacked.");
            foreach(var hex in new[]{"FFFFFF","000000","008272","EAD537"})
            {
                var c=AppearanceSettings.Decode(hex)!.Value;
                if(AppearanceSettings.Light(AppearanceSettings.Ink(c,true))<.36 ||
                    AppearanceSettings.Light(AppearanceSettings.Ink(c,false))>.125)
                    throw new InvalidOperationException("Insufficient contrast.");
            }
            string probe;
            try {using var joy=new VirtualWheel();probe=joy.Probe();}
            catch(Exception ex) {probe=ex.Message;}
            File.WriteAllText("Wheel-check.txt","UI OK\n"+probe+
                "\nPASS theme preview, cancel, persistence, resizing and transparent logo"+
                "\nPASS WinUI startup, UDP and TCP pairing plus QR refresh on loopback"+
                "\nPASS binding tools layout and active profile discovery");
        }
        catch(Exception ex) {App.DiagnosticFailure(ex);}
        finally {Close();}
    }

    private static void CheckProfiles()
    {
        // No access to installed games or real user profiles in --check.
        var temp=Directory.CreateTempSubdirectory("Wheel-profiles-");
        try
        {
            foreach(var kind in new[]{"profiles","steam_profiles","profiles(1.60).bak","steam_profiles_backup"})
            {
                var dir=temp.CreateSubdirectory(Path.Combine(kind,"54657374"));
                File.WriteAllText(Path.Combine(dir.FullName,"controls.sii"),"test");
                File.WriteAllText(Path.Combine(dir.FullName,"controls.sii.wheel-01.bak"),"backup");
            }
            var files=ActiveControls(temp.FullName).ToArray();
            if(files.Length!=2 || files.Any(f=>f.Name!="controls.sii" || !ProfileLabel(f).StartsWith("Test ")))
                throw new InvalidOperationException("Binding tools included the wrong profiles.");
        }
        finally {temp.Delete(true);}
    }

    private async Task CheckWifi()
    {
        ActivateWifi();
        var initial=lan??throw new InvalidOperationException("No listener after selecting the first adapter. "+Hint.Text);
        ActivateWifi();
        if(!ReferenceEquals(initial,lan) || QR.Source==null || !DiagnosticButton.IsEnabled)
            throw new InvalidOperationException("Re-selecting Wi-Fi invalidated the pairing code.");
        using var limit=new CancellationTokenSource(TimeSpan.FromSeconds(8));
        var ct=limit.Token;
        foreach(bool tcp in new[]{false,true})
        {
            if(tcp) ReloadLan();
            var link=lan??throw new InvalidOperationException("Missing listener after refresh.");
            string[] parts=link.Payload.Split('|');
            if(parts.Length!=3 || parts[0]!="ETS2W1" || parts[1]!=Address.Text ||
                !IPAddress.IsLoopback(link.Address.Address) || link.Channels!="UDP + TCP" ||
                (tcp && initial.Code==link.Code)) throw new InvalidOperationException("Incorrect pairing data.");
            byte[] key=Convert.FromHexString(parts[2]);
            using var streamPhone=tcp ? new TcpClient(AddressFamily.InterNetwork):null;
            using var udpPhone=tcp ? null:new UdpClient(AddressFamily.InterNetwork);
            if(tcp) await streamPhone!.ConnectAsync(link.Address,ct);
            else udpPhone!.Connect(link.Address);
            var report=new byte[Wire.Length];
            report[0]=0x51;
            for(byte count=1;count<=2;count++)
            {
                report[2]=count;
                var sent=Wire.Sign(report,key);
                var reply=new byte[Wire.DatagramLength];
                if(tcp)
                {
                    var stream=streamPhone!.GetStream();
                    await stream.WriteAsync(sent,ct);
                    await stream.ReadExactlyAsync(reply,ct);
                }
                else
                {
                    if(count>1) await Task.Delay(60,ct);
                    await udpPhone!.SendAsync(sent,ct);
                    reply=(await udpPhone.ReceiveAsync(ct)).Buffer;
                }
                if(!Wire.Authenticate(reply,key) || reply[0]!=0x52 ||
                    ((reply[1] & (byte)Status.Linked)!=0)!=(count==2) ||
                    BinaryPrimitives.ReadUInt32LittleEndian(reply.AsSpan(4))==0)
                    throw new InvalidOperationException("Missing signed handshake.");
                Array.Copy(reply,4,report,4,4);
            }
            if(engine.Inspect().Peer==null) throw new InvalidOperationException("UI did not observe the paired device.");
        }
        ReloadLan();
        Draw();
    }

    private async Task CheckResizing()
    {
        // Test the client widths encountered when dragging either edge
        // across the content width limit and restoring from a wide viewport.
        foreach(int width in new[]{1024,1600,1920,1360,852,720,1440,1024})
        {
            Root.Width=width;
            await Task.Delay(90);
            Root.UpdateLayout();
            if(!BindKeysButton.IsLoaded || BindKeysButton.ActualWidth<65 || Tools.ActualWidth>Cards.ActualWidth ||
               (ToolsLabel.Visibility==Visibility.Visible && Tools.ActualWidth+ToolsLabel.DesiredSize.Width>Cards.ActualWidth))
                throw new InvalidOperationException($"Binding tools overlap at {width}.");
            foreach(var section in new FrameworkElement[]{Header,Cards})
            {
                var x=section.TransformToVisual(Root).TransformPoint(new Windows.Foundation.Point(0,0)).X;
                double right=Root.ActualWidth-x-section.ActualWidth;
                if(Math.Abs(x-right)>2 || Math.Abs(section.ActualWidth-Math.Min(1280,width-52))>2)
                    throw new InvalidOperationException($"{section.Name} viewport {Root.ActualWidth}, left {x}, right {right}, content {section.ActualWidth}.");
            }
        }
    }

    private async Task CheckLogo()
    {
        var image=new RenderTargetBitmap();
        await image.RenderAsync(Brand);
        using var reader=DataReader.FromBuffer(await image.GetPixelsAsync());
        byte[] pixels=new byte[reader.UnconsumedBufferLength];
        reader.ReadBytes(pixels);
        if(pixels.Length==0 || pixels[3]!=0 || pixels[^1]!=0 ||
            !Enumerable.Range(0,pixels.Length/4).Any(i=>pixels[4*i+3]>200))
            throw new InvalidOperationException("Title-bar logo must have transparent corners and visible artwork.");
    }

    private async Task CheckAppearance(ContentDialog dialog,ComboBox theme,ToggleSwitch follow,
        Expander custom,ColorPicker picker)
    {
        try
        {
            await Task.Delay(300);
            theme.SelectedIndex=1;
            follow.IsOn=true;
            custom.IsExpanded=true;
            await Task.Delay(300);
            if(current!=new AppearanceSettings(1) || !dialog.IsLoaded || !picker.IsLoaded)
                throw new InvalidOperationException("System accent or appearance picker failed to open.");
            picker.Color=AppearanceSettings.Decode("F6B94D")!.Value;
            await Task.Delay(150);
            if(current!=new AppearanceSettings(1,"F6B94D") || follow.IsOn)
                throw new InvalidOperationException("Color preview failed.");
            string path=Path.GetFullPath("Wheel-check-appearance.json");
            current.Write(path);
            if(AppearanceSettings.Read(path)!=current) throw new InvalidOperationException("Palette did not persist.");
            File.WriteAllText(path,"invalid");
            if(AppearanceSettings.Read(path)!=new AppearanceSettings()) throw new InvalidOperationException("Invalid palette not reset.");
        }
        finally {dialog.Hide();}
    }

    private async Task Capture(string path)
    {
        var render=new RenderTargetBitmap();
        await render.RenderAsync(Root);
        using var pixels=DataReader.FromBuffer(await render.GetPixelsAsync());
        byte[] bytes=new byte[pixels.UnconsumedBufferLength];
        pixels.ReadBytes(bytes);
        if(bytes.Length<1024 || bytes.All(value=>value==0))
            throw new InvalidOperationException("WinUI returned an empty surface.");
        using var output=File.Create(path);
        using var stream=output.AsRandomAccessStream();
        var png=await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId,stream);
        png.SetPixelData(BitmapPixelFormat.Bgra8,BitmapAlphaMode.Premultiplied,
            (uint)render.PixelWidth,(uint)render.PixelHeight,96,96,bytes);
        await png.FlushAsync();
    }
}
