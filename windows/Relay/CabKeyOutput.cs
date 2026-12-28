using System.Diagnostics;
using System.Runtime.InteropServices;
using Wheel.Core;

namespace WheelRelay;

interface IGameKeyboard
{
    bool GameFocused { get; }
    bool Set(ushort scanCode, bool down);
}

// Tracks only keys this receiver pressed. Repeated full-state packets cannot
// repeat an interaction. A held key is never re-pressed after a focus change.
sealed class CabKeyOutput(IGameKeyboard device)
{
    const ushort Enter = 0x1C;
    private CabKeys previous;
    private bool enterDown;
    private ushort viewDown;
    public bool Blocked {get; private set;}

    public static ushort Scan(CabView view) => view switch
    {
        CabView.Left => 0x4B,
        CabView.Ahead => 0x4C,
        CabView.Right => 0x4D,
        CabView.LeftFront => 0x47,
        CabView.Middle => 0x48,
        CabView.RightFront => 0x49,
        _ => 0
    };

    public void Apply(CabKeys desired)
    {
        bool focused=desired!=default && device.GameFocused;
        ushort next=Scan(desired.View);
        if (enterDown && (!focused || !desired.Enter) && device.Set(Enter,false)) enterDown=false;
        if (viewDown!=0 && (!focused || next!=viewDown) && device.Set(viewDown,false)) viewDown=0;
        if (focused)
        {
            if (desired.Enter && !previous.Enter && !enterDown) enterDown=device.Set(Enter,true);
            if (next!=0 && desired.View!=previous.View && viewDown==0 && device.Set(next,true)) viewDown=next;
        }
        Blocked=desired!=default && (!focused || enterDown!=desired.Enter || next!=viewDown);
        previous=desired;
    }
}

sealed class EtsKeyboard : IGameKeyboard
{
    private nint gameWindow;
    private uint gamePid;

    public bool GameFocused
    {
        get
        {
            nint hwnd=GetForegroundWindow();
            if (hwnd==0 || GetWindowThreadProcessId(hwnd,out uint pid)==0 || pid==0) return false;
            if (hwnd==gameWindow && pid==gamePid) return true;
            try
            {
                using var p=Process.GetProcessById((int)pid);
                if (!string.Equals(p.ProcessName,"eurotrucks2",StringComparison.OrdinalIgnoreCase)) return false;
                gameWindow=hwnd; gamePid=pid;
                return true;
            }
            catch(Exception e) when(e is ArgumentException or InvalidOperationException or System.ComponentModel.Win32Exception)
            {
                return false;
            }
        }
    }

    // x64 INPUT has an 8-byte header and a 32-byte union. Use physical keypad
    // scan codes without KEYEVENTF_EXTENDEDKEY so DirectInput sees Num 4..9.
    [StructLayout(LayoutKind.Explicit,Size=40)]
    private struct NativeInput
    {
        [FieldOffset(0)] public uint Type;
        [FieldOffset(10)] public ushort Scan;
        [FieldOffset(12)] public uint Flags;
    }
    [DllImport("user32.dll")] static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(nint window,out uint pid);
    [DllImport("user32.dll",SetLastError=true)] static extern uint SendInput(uint count,ref NativeInput input,int size);

    public bool Set(ushort scanCode,bool down)
    {
        if (scanCode is not (0x1C or 0x4B or 0x4C or 0x4D or 0x47 or 0x48 or 0x49)) return false;
        if (down && !GameFocused) return false;
        var input=new NativeInput {Type=1,Scan=scanCode,Flags=0x0008u | (down ? 0u : 0x0002u)};
        return SendInput(1,ref input,Marshal.SizeOf<NativeInput>())==1;
    }
}
