using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Graphics.Imaging;
using Windows.Storage.Streams;

namespace WheelRelay;

public sealed partial class MainWindow
{
    // --check exercises the shipped XAML and QR renderer without opening
    // sockets, pairing a phone, acquiring vJoy or issuing keyboard input.
    private async void CheckWindow()
    {
        try
        {
            Mode(false);
            configuring=true;
            Network.Items.Add("192.168.1.100   ·   Wi-Fi");
            Network.SelectedIndex=0;
            QR.Source=RenderCode("OFFLINE|192.168.1.100|00000000000000000000000000000000");
            Address.Text="192.168.1.100";
            Hint.Text="在手机上打开掌舵，选择 Wi-Fi 扫描配对码。";
            for(int theme=1;theme<=2;theme++)
            {
                string hex=theme==1?"008272":"7AC9FA";
                ApplyAppearance(new(theme,hex));
                await Task.Delay(250);
                Root.UpdateLayout();
                if(Root.ActualWidth<900 || Root.ActualHeight<600 ||
                    Network.SelectedItem?.ToString()?.Contains("192.168.1.100")!=true ||
                    QR.ActualWidth<150 || DrivingCard.ActualWidth<350 ||
                    Root.ActualTheme!=(theme==1 ? ElementTheme.Light:ElementTheme.Dark) ||
                    AppearanceSettings.Encode(Brush("Accent").Color)!=hex)
                    throw new InvalidOperationException($"WinUI layout/theme check failed {Root.ActualWidth} x {Root.ActualHeight}, {Root.ActualTheme}.");
                await Capture(theme==1?"Wheel-preview.png":"Wheel-dark.png");
            }
            var before=current;
            await AppearanceDialog();
            if(before!=current) throw new InvalidOperationException("Cancel did not restore the previous palette.");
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
            File.WriteAllText("Wheel-check.txt","UI OK\n"+probe+"\nPASS theme preview, cancel, persistence and narrow layout");
        }
        catch(Exception ex) {App.DiagnosticFailure(ex);}
        finally {Close();}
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
