using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using Wheel.Core;

namespace WheelRelay;

readonly record struct Activity(string Device, bool Ready, string? Peer, InputFrame Frame, bool Driving, Truck Truck, long Packets, long Skips, bool KeyBlocked);
sealed class Engine : IDisposable
{
    private readonly Session session=new();
    private readonly object gate=new();
    private readonly IWheelOutput wheel;
    private readonly CabKeyOutput keyboard;
    private readonly TruckReader reader;
    private readonly System.Threading.Timer timer;
    private string device="尚未启用";
    private Truck truck;
    private bool closed;
    private int ticking;
    private int generation;
    private long nextSample;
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
        if (!wheel.Ready) { keyboard.Apply(default); return; }
        try
        {
            if (wheel.Write(session.Current(now)))
            {
                keyboard.Apply(session.Driving ? session.Last.Keys : default);
                return;
            }
            device="vJoy 失去连接，请重新启用";
        }
        catch (Exception ex) {device=ex.Message;}
        session.Stop();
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
    public byte[]? Reply(int epoch)
    {
        lock(gate) return !closed && generation==epoch ? session.Reply(wheel.Ready,truck,keyboard.Blocked) : null;
    }
    public Activity Inspect()
    {
        lock(gate) return new(device,wheel.Ready,session.Peer, session.Last,session.Driving,truck,session.Accepted,session.Missing,keyboard.Blocked);
    }
    public void Dispose()
    {
        lock(gate) {closed=true;timer.Dispose();Release();reader.Dispose();}
    }
}

sealed class LanLink : IDisposable
{
    private readonly UdpClient udp;
    private readonly byte[] key=RandomNumberGenerator.GetBytes(16);
    private readonly CancellationTokenSource stop=new();
    public string Code => Convert.ToHexString(key);
    public string Payload { get; }
    public IPEndPoint Address { get; }
    public LanLink(IPAddress ip, Engine engine, Action<string> error, int port=Wire.Port)
    {
        udp=new UdpClient(new IPEndPoint(ip,port));
        Address=(IPEndPoint)udp.Client.LocalEndPoint!;
        Payload=$"ETS2W1|{ip}|{Code}";
        int epoch=engine.Generation;
        var ct=stop.Token;
        _=Task.Run(async ()=>
        {
            long lastSent=-100;
            try
            {
                while (!ct.IsCancellationRequested)
                {
                    UdpReceiveResult message;
                    try { message=await udp.ReceiveAsync(ct); }
                    catch(SocketException e) when (e.SocketErrorCode==SocketError.ConnectionReset) {continue;}
                    if (!Wire.Authenticate(message.Buffer,key)) continue;
                    if (!engine.Receive(epoch,message.RemoteEndPoint.ToString(),message.Buffer.AsSpan(0,Wire.Length))) continue;
                    long now=Environment.TickCount64;
                    if (now-lastSent<38) continue;
                    lastSent=now;
                    if(engine.Reply(epoch) is not { } reply) break;
                    await udp.SendAsync(Wire.Sign(reply,key),message.RemoteEndPoint,ct);
                }
            }
            catch(Exception e) when (e is SocketException or ObjectDisposedException or OperationCanceledException)
            {
                if (!ct.IsCancellationRequested) error(e.Message);
            }
        });
    }
    public void Dispose() {stop.Cancel();udp.Dispose();stop.Dispose();}
}
