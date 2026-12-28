using System.Text.Json;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.UI;
using Windows.UI.ViewManagement;

namespace WheelRelay;

internal sealed record AppearanceSettings(int Theme=0,string? Hex=null)
{
    internal static string Location => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "ETS2iPhoneWheel","appearance.json");

    internal static AppearanceSettings Read(string? path=null)
    {
        try
        {
            var saved=JsonSerializer.Deserialize<AppearanceSettings>(File.ReadAllText(path??Location));
            if(saved is {Theme:>=0 and <=2} && (saved.Hex==null || Decode(saved.Hex)!=null)) return saved;
        }
        catch(Exception ex) when(ex is IOException or UnauthorizedAccessException or JsonException) { }
        return new();
    }
    internal void Write(string? path=null)
    {
        path??=Location;
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        string next=path+".tmp";
        File.WriteAllText(next,JsonSerializer.Serialize(this));
        File.Move(next,path,true);
    }
    internal static Color? Decode(string? hex)
    {
        if(hex==null || hex.Length!=6 || !hex.All(Uri.IsHexDigit)) return null;
        byte[] bytes=Convert.FromHexString(hex);
        return Color.FromArgb(255,bytes[0],bytes[1],bytes[2]);
    }
    internal static string Encode(Color c)=>$"{c.R:X2}{c.G:X2}{c.B:X2}";

    // Keep text legible even for custom white, yellow or near-black accents.
    internal static double Light(Color c)
    {
        static double Channel(byte b)
        {
            double z=b/255.0;
            return z<=0.04045 ? z/12.92:Math.Pow((z+0.055)/1.055,2.4);
        }
        return .2126*Channel(c.R)+.7152*Channel(c.G)+.0722*Channel(c.B);
    }
    internal static Color Ink(Color c,bool dark)
    {
        while(dark?Light(c)<.36:Light(c)>.125)
        {
            byte Shift(byte b)=>(byte)(dark?255-(255-b)*.875:b*.875);
            c=Color.FromArgb(255,Shift(c.R),Shift(c.G),Shift(c.B));
        }
        return c;
    }
}

public sealed partial class MainWindow
{
    private readonly UISettings systemColors=new();
    private AppearanceSettings current=new();
    private Color SystemAccent=>systemColors.GetColorValue(UIColorType.Accent);

    private void ConfigureAppearance()
    {
        if(!checkMode) current=AppearanceSettings.Read();
        foreach(var (state,color) in new[]{("","Accent"),("PointerOver","AccentHover"),("Pressed","AccentPressed")})
        {
            Root.Resources["ToggleButtonBackgroundChecked"+state]=Brush(color);
            Root.Resources["ToggleButtonForegroundChecked"+state]=Brush("OnAccent");
            Power.Resources["ButtonBackground"+state]=Brush(color);
            Power.Resources["ButtonForeground"+state]=Brush("OnAccent");
        }
        Root.ActualThemeChanged+=(_,_)=>ApplyColors();
        systemColors.ColorValuesChanged+=ColorsChanged;
        ApplyAppearance(current);
    }
    private void ColorsChanged(UISettings sender,object args)
    {
        DispatcherQueue.TryEnqueue(()=>{if(!closed) ApplyColors();});
    }
    private void ApplyAppearance(AppearanceSettings settings)
    {
        current=settings;
        Root.RequestedTheme=current.Theme switch {1=>ElementTheme.Light,2=>ElementTheme.Dark,_=>ElementTheme.Default};
        ApplyColors();
    }
    private SolidColorBrush Brush(string key)=>(SolidColorBrush)Root.Resources[key];
    private void ApplyColors()
    {
        bool dark=Root.ActualTheme==ElementTheme.Dark;
        Color accent=AppearanceSettings.Decode(current.Hex)??SystemAccent;
        var ink=AppearanceSettings.Ink(accent,dark);
        var on=AppearanceSettings.Light(accent)>.179 ? Microsoft.UI.Colors.Black:Microsoft.UI.Colors.White;
        Brush("Accent").Color=Brush("AccentHover").Color=Brush("AccentPressed").Color=accent;
        Brush("OnAccent").Color=on;
        Brush("AccentText").Color=ink;
        Brush("Marker").Color=dark ? Microsoft.UI.Colors.Black:Microsoft.UI.Colors.White;
        Brush("BrakeInk").Color=dark?Color.FromArgb(255,255,148,145):Color.FromArgb(255,187,48,55);
        Brush("Wash").Color=Color.FromArgb(dark?(byte)35:(byte)22,ink.R,ink.G,ink.B);
        var baseColor=dark ? (byte)33:(byte)244;
        Root.Background=SystemBackdrop==null
            ? new SolidColorBrush(Color.FromArgb(255,baseColor,baseColor,baseColor)):null;
        var bar=AppWindow.TitleBar;
        bar.ButtonBackgroundColor=bar.ButtonInactiveBackgroundColor=Microsoft.UI.Colors.Transparent;
        bar.ButtonForegroundColor=dark?Microsoft.UI.Colors.White:Microsoft.UI.Colors.Black;
        bar.ButtonHoverBackgroundColor=Brush("Wash").Color;
        bar.ButtonHoverForegroundColor=ink;
    }

    private async void EditAppearance(object sender,RoutedEventArgs e)=>await AppearanceDialog();
    private async Task AppearanceDialog()
    {
        var original=current;
        var theme=new ComboBox {Header="外观",HorizontalAlignment=HorizontalAlignment.Stretch};
        foreach(var text in new[]{"跟随 Windows","浅色","深色"}) theme.Items.Add(text);
        theme.SelectedIndex=original.Theme;
        var follow=new ToggleSwitch {Header="使用 Windows 强调色",IsOn=original.Hex==null};
        var picker=new ColorPicker {
            Color=AppearanceSettings.Decode(original.Hex)??SystemAccent,IsAlphaEnabled=false,
            IsMoreButtonVisible=true, IsColorSliderVisible=true, IsHexInputVisible=true,
            HorizontalAlignment=HorizontalAlignment.Center
        };
        var presets=new StackPanel {Orientation=Orientation.Horizontal,Spacing=10};
        var choices=new[]{("湖蓝","0078D4"),("青绿","008272"),("珊瑚","DF614D"),("琥珀","F6B94D"),("紫罗兰","8055B5")};
        foreach(var (name,hex) in choices)
        {
            var color=AppearanceSettings.Decode(hex)!.Value;
            var button=new Button {Content=new Border {
                Background=new SolidColorBrush(color), CornerRadius=new CornerRadius(12),Width=24,Height=24
            },Padding=new Thickness(6)};
            Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(button,name);
            ToolTipService.SetToolTip(button,name);
            button.Click+=(_,_)=>{picker.Color=color;follow.IsOn=false;};
            presets.Children.Add(button);
        }
        var custom=new Expander {Header="自定义颜色",Content=picker,HorizontalAlignment=HorizontalAlignment.Stretch};
        var content=new StackPanel {Spacing=12,Children={theme,follow,presets,custom}};
        var dialog=new ContentDialog {
            XamlRoot=Root.XamlRoot, Title="个性化",Content=content,
            PrimaryButtonText="保存", CloseButtonText="取消",DefaultButton=ContentDialogButton.Primary
        };
        void Preview()
        {
            if(theme.SelectedIndex<0) return;
            ApplyAppearance(new(theme.SelectedIndex,follow.IsOn?null:AppearanceSettings.Encode(picker.Color)));
            dialog.RequestedTheme=Root.ActualTheme;
        }
        theme.SelectionChanged+=(_,_)=>Preview();
        follow.Toggled+=(_,_)=>Preview();
        picker.ColorChanged+=(_,_)=>{follow.IsOn=false;Preview();};
        dialog.RequestedTheme=Root.ActualTheme;
        var result=dialog.ShowAsync();
        if(checkMode) await CheckAppearance(dialog,theme,follow,custom,picker);
        if(await result!=ContentDialogResult.Primary)
        {
            ApplyAppearance(original);
            return;
        }
        if(checkMode) return;
        try { current.Write(); }
        catch(Exception ex) when(ex is IOException or UnauthorizedAccessException)
        {
            Hint.Text="本次配色已应用，保存失败。"+ex.Message;
        }
    }
}
