using Microsoft.UI.Xaml;

namespace WheelRelay;

public partial class App : Application
{
    private MainWindow? window;
    public App()
    {
        InitializeComponent();
        if (CheckMode)
        {
            UnhandledException+=(_,args)=>{
                DiagnosticFailure(args.Exception);
                args.Handled = true;
                Exit();
            };
        }
    }
    private static bool CheckMode => Environment.GetCommandLineArgs().Skip(1).Contains("--check");
    internal static void DiagnosticFailure(Exception ex)
    {
        Environment.ExitCode=1;
        File.WriteAllText("Wheel-check.txt",ex.ToString());
    }
    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        try
        {
            window=new MainWindow(CheckMode);
            window.Activate();
        }
        catch(Exception ex) when(CheckMode)
        {
            DiagnosticFailure(ex);
            Exit();
        }
    }
}
