using System.IO;
using System.IO.MemoryMappedFiles;
using System.Runtime.InteropServices;
using Wheel.Core;

namespace WheelRelay;

interface IWheelOutput : IDisposable
{
    bool Ready { get; }
    string Open();
    bool Write(Output frame);
}

// Load the installed x64 feeder, never a DLL from an arbitrary working directory.
sealed class VirtualWheel : IWheelOutput
{
    const string Dll = "vJoyInterface.dll";
    const uint Id = 1;
    const string Missing = "未找到 x64 vJoy，请安装 2.2.2.0。";
    public bool Ready { get; private set; }
    private Output? last;
    private static nint module;
    static VirtualWheel()
    {
        NativeLibrary.SetDllImportResolver(typeof(VirtualWheel).Assembly, (name, _, _) =>
        {
            if (name != Dll) return IntPtr.Zero;
            if (module != 0) return module;
            var path = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
                "vJoy","x64",Dll);
            if (!File.Exists(path)) throw new DllNotFoundException(Missing);
            module = NativeLibrary.Load(path,typeof(VirtualWheel).Assembly,
                DllImportSearchPath.UseDllDirectoryForDependencies | DllImportSearchPath.System32);
            return module;
        });
    }

    [DllImport(Dll)] static extern bool vJoyEnabled();
    [DllImport(Dll)] static extern int GetVJDStatus(uint id);
    [DllImport(Dll)] static extern int GetVJDButtonNumber(uint id);
    [DllImport(Dll)] static extern bool GetVJDAxisExist(uint id, uint usage);
    [DllImport(Dll)] static extern bool AcquireVJD(uint id);
    [DllImport(Dll)] static extern void RelinquishVJD(uint id);
    [DllImport(Dll)] static extern bool SetAxis(int value, uint id, uint usage);
    [DllImport(Dll)] static extern bool SetBtn(bool down, uint id, byte button);

    public string Probe()
    {
        if (!vJoyEnabled()) throw new InvalidOperationException("vJoy 驱动已禁用。");
        int status=GetVJDStatus(Id);
        if (status==2) throw new InvalidOperationException("vJoy 设备 1 已被占用。请先在其他接收器窗口释放设备，或退出正在使用它的控制程序。");
        if (status!=0 && status!=1) throw new InvalidOperationException("找不到 vJoy 设备 1。");
        for (uint axis=0x30; axis<=0x34; axis++)
            if (!GetVJDAxisExist(Id,axis)) throw new InvalidOperationException("请配置 vJoy 设备 1 的 X、Y、Z、Rx、Ry 轴。");
        int count=GetVJDButtonNumber(Id);
        if (count<32) throw new InvalidOperationException("请将 vJoy 设备 1 的按键数设为 32 或更多。");
        return $"vJoy 1 · 5 轴 / {count} 键";
    }
    public string Open()
    {
        string result=Probe();
        if (!AcquireVJD(Id)) throw new InvalidOperationException("无法取得 vJoy 设备 1。");
        Ready=true;
        if (!Write(Output.Idle)) { Dispose(); throw new InvalidOperationException("vJoy 初始写入失败。"); }
        return result;
    }
    public bool Write(Output frame)
    {
        if (!Ready) return false;
        if (last==frame) return true;
        var prev=last;
        bool ok=true;
        if (prev?.X!=frame.X) ok &= SetAxis(frame.X,Id,0x30);
        if (prev?.Y!=frame.Y) ok &= SetAxis(frame.Y,Id,0x31);
        if (prev?.Z!=frame.Z) ok &= SetAxis(frame.Z,Id,0x32);
        if (prev?.Rx!=frame.Rx) ok &= SetAxis(frame.Rx,Id,0x33);
        if (prev?.Ry!=frame.Ry) ok &= SetAxis(frame.Ry,Id,0x34);
        var delta=prev.HasValue ? prev.Value.Buttons^frame.Buttons : uint.MaxValue;
        for (byte bit=0;bit<32;bit++)
            if ((delta&(1u<<bit))!=0) ok &= SetBtn((frame.Buttons&(1u<<bit))!=0,Id,(byte)(bit+1));
        last=ok ? frame : null;
        return ok;
    }
    public void Dispose()
    {
        if (!Ready) return;
        try { Write(Output.Idle); }
        finally { RelinquishVJD(Id); Ready=false; last=null; }
    }
}

sealed class TruckReader(string mapName = @"Local\ETS2.iPhone.Wheel.Telemetry.1") : IDisposable
{
    private MemoryMappedFile? file;
    private MemoryMappedViewAccessor? view;
    private long retryAt;
    private readonly Telemetry telemetry = new();
    private Sample sample;
    public Truck Read(long now)
    {
        try
        {
            if (view == null)
            {
                if (now < retryAt) return default;
                retryAt=now+1000;
                file=MemoryMappedFile.OpenExisting(mapName,MemoryMappedFileRights.Read);
                view=file.CreateViewAccessor(0,64,MemoryMappedFileAccess.Read);
            }
            var v=view;
            int serial=v.ReadInt32(0);
            Thread.MemoryBarrier();
            if ((serial & 1)==0 && v.ReadUInt32(4)==0x31574D54)
            {
                var next=new Sample(v.ReadInt64(8),v.ReadUInt32(16),v.ReadSingle(20),v.ReadInt32(24),
                    v.ReadByte(28),v.ReadSingle(32),v.ReadSingle(36),v.ReadSingle(40),v.ReadSingle(44),
                    v.ReadSingle(48),v.ReadSingle(52),v.ReadSingle(56),v.ReadInt32(60)!=0);
                Thread.MemoryBarrier();
                if (serial==v.ReadInt32(0)) sample=next;
            }
            // The DLL timestamps with Win32 GetTickCount64, independent of .NET's tick origin.
            return telemetry.Update(sample,(long)GetTickCount64());
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException)
        { Dispose(); return default; }
    }
    [DllImport("kernel32.dll")] static extern ulong GetTickCount64();
    public void Dispose() { view?.Dispose(); file?.Dispose(); view=null; file=null; }
}
