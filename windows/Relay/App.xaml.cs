using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace WheelRelay;

public partial class App : Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        if (e.Args.Length==1 && e.Args[0]=="--check")
        {
            // Offline diagnostic: query vJoy capability, do not acquire the controller.
            try
            {
                var window=new MainWindow(true);
                var screen=(FrameworkElement)window.Content;
                window.Content=null;
                var surface=new System.Windows.Controls.Border { Background=window.Background, Child=screen };
                System.Windows.Documents.TextElement.SetForeground(surface,window.Foreground);
                System.Windows.Documents.TextElement.SetFontFamily(surface,window.FontFamily);
                System.Windows.Documents.TextElement.SetFontSize(surface,window.FontSize);
                surface.Measure(new Size(952,746));
                surface.Arrange(new Rect(0,0,952,746));
                surface.UpdateLayout();
                if(screen.ActualHeight<500) throw new InvalidOperationException("Window did not render.");
                var field=window.Network.Template.FindName("Chosen",window.Network) as System.Windows.Controls.TextBlock;
                if(field?.Text.Contains("192.168.1.100")!=true) throw new InvalidOperationException("Adapter name did not render.");
                var bmp=new RenderTargetBitmap(952,746,96,96,PixelFormats.Pbgra32);
                bmp.Render(surface);
                var png=new PngBitmapEncoder();
                png.Frames.Add(BitmapFrame.Create(bmp));
                using var output=File.Create("Wheel-preview.png");
                png.Save(output);
                string probe;
                try { using var joy=new VirtualWheel(); probe=joy.Probe(); }
                catch(Exception ex) {probe=ex.Message;}
                File.WriteAllText("Wheel-check.txt","UI OK\n"+probe);
                window.Close(); Shutdown(0);
            }
            catch (Exception ex) {File.WriteAllText("Wheel-check.txt",ex.ToString()); Shutdown(1);}
            return;
        }
        MainWindow=new MainWindow();
        MainWindow.Show();
    }
}
