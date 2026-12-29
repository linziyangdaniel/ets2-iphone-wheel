using Wheel.Core;

namespace WheelRelay;

readonly record struct Activity(string Device, bool Ready, string? Peer, InputFrame Frame, bool Driving, Truck Truck, long Packets, long Skips, bool KeyBlocked, uint RecentButtons);
sealed class Engine : IDisposable
{
    private readonly Session session=new();
    private readonly object gate=new();
    private readonly IWheelOutput wheel;
    private readonly CabKeyOutput keyboard;
    private readonly TruckReader reader;
    private readonly System.Threading.Timer timer;
    private string device="vJoy 尚未启用";
    private Truck truck;
    private bool closed;
    private int ticking;
    private int generation;
    private long nextSample;
    private long lastPress;
    private uint recentButtons;
    public int Generation {get {lock(gate) return generation;}}

    public Engine(IWheelOutput? output=null, TruckReader? telemetry=null, IGameKeyboard? keys=null)
    {
        wheel=output ?? new VirtualWheel();
        keyboard=new CabKeyOutput(keys ?? new EtsKeyboard());
        reader=telemetry ?? new TruckReader();
        timer=new System.Threading.Timer(_=>Tick(),null,0,8);
    }
    public string Enable()
    {
        lock(gate)
        {
            if (wheel.Ready) return device;
            try { return device=wheel.Open(); }
            catch (Exception ex) {return device=ex.Message;}
        }
    }
    public void Disconnect()
    {
        lock(gate)
        {
            generation++;
            session.Reset();
            Apply(Environment.TickCount64);
        }
    }
    public void Release()
    {
        lock(gate)
        {
            EmergencyStop();
            wheel.Dispose();
            device="已释放 vJoy";
        }
    }
    public void EmergencyStop(int? epoch=null)
    {
        lock(gate)
        {
            if (epoch.HasValue && epoch!=generation) return;
            session.Stop();
            Apply(Environment.TickCount64);
        }
    }
    void Apply(long now)
    {
        if(!session.Driving) recentButtons=0;
        if (!wheel.Ready) { keyboard.Apply(default); return; }
        try
        {
            var output=session.Current(now);
            if (wheel.Write(output))
            {
                // A short horn tap can fall between two 70 ms UI refreshes.
                // Remember successful output for the display only, never for vJoy.
                if(output.Buttons!=0)
                {
                    recentButtons=output.Buttons;
                    lastPress=now;
                }
                keyboard.Apply(session.Driving ? session.Last.Keys : default);
                return;
            }
            device="vJoy 失去连接，请重新启用";
        }
        catch (Exception ex) {device=ex.Message;}
        session.Stop();
        recentButtons=0;
        keyboard.Apply(default);
        wheel.Dispose();
    }
    void Tick()
    {
        if (Interlocked.Exchange(ref ticking,1)!=0) return;
        try
        {
            lock(gate)
            {
                if (closed) return;
                long now=Environment.TickCount64;
                session.Tick(now);
                Apply(now);
                if(now>=nextSample) {truck=reader.Read(now); nextSample=now+16;}
            }
        }
        finally { Volatile.Write(ref ticking,0); }
    }
    public bool Receive(int epoch,string peer,ReadOnlySpan<byte> frame)
    {
        if (!InputFrame.TryRead(frame,out var f)) return false;
        lock(gate)
        {
            if (epoch!=generation || closed) return false;
            long now=Environment.TickCount64;
            session.Tick(now);
            if (session.Peer!=null && session.Peer!=peer) return false;
            if (session.Receive(peer,f,now,wheel.Ready)) Apply(now);
            return true; // Also answer an authenticated hello with our current challenge.
        }
    }
    public void EndStream(int epoch,string peer)
    {
        lock(gate)
        {
            if(closed || epoch!=generation || session.Peer!=peer) return;
            session.Reset();
            Apply(Environment.TickCount64);
        }
    }
    public byte[]? Reply(int epoch)
    {
        lock(gate) return !closed && generation==epoch ? session.Reply(wheel.Ready,truck,keyboard.Blocked) : null;
    }
    public Activity Inspect()
    {
        lock(gate) return new(device,wheel.Ready,session.Peer, session.Last,session.Driving,truck,session.Accepted,
            session.Missing,keyboard.Blocked,session.Driving && Environment.TickCount64-lastPress<2000 ? recentButtons : 0);
    }
    public void Dispose()
    {
        lock(gate) {closed=true;timer.Dispose();Release();reader.Dispose();}
    }
}
