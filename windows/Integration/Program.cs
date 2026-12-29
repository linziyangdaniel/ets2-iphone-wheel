using System.Buffers.Binary;
using System.Diagnostics;
using System.IO.MemoryMappedFiles;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using Wheel.Core;
using WheelRelay;

static void Check(bool success, string label)
{
    if (!success) throw new Exception("FAIL " + label);
    Console.WriteLine("PASS " + label);
}
static async Task WaitFor(Func<bool> ready, string label)
{
    var watch=Stopwatch.StartNew();
    while(!ready() && watch.ElapsedMilliseconds<2200) await Task.Delay(5);
    Check(ready(),label);
}
var mapName=@"Local\Wheel.Integration."+Guid.NewGuid().ToString("N");
using var map=MemoryMappedFile.CreateNew(mapName,64);
using var view=map.CreateViewAccessor();
void Publish(int serial,bool paused)
{
    view.Write(0,serial-1);
    view.Write(4,0x31574D54u);
    view.Write(8,Native.GetTickCount64());
    view.Write(16,7u);
    view.Write(20,25f);
    view.Write(24,-2);
    view.Write(28,0x29);
    view.Write(32,34.5f);
    view.Write(36,-2f);
    view.Write(60,paused ? 1 : 0);
    Thread.MemoryBarrier();
    view.Write(0,serial);
}
Publish(2,false);
using (var verifier=new TruckReader(mapName))
{
    var status=verifier.Read(Environment.TickCount64);
    Check(status is { Live:true, Gear:-2, SpeedTenths:900, Lamps:0x29, Heading:34.5f, Pitch:-2f, HeadValid:true },"native snapshot layout");
    view.Write(0,3); view.Write(20,100f);
    Check(verifier.Read(Environment.TickCount64).SpeedTenths==900,"reader ignores a torn frame");
    Publish(4,true);
    Check(!verifier.Read(Environment.TickCount64).Live,"paused game disables telemetry");
}
var device=new MockDevice();
var keys=new MockKeyboard();
using var engine=new Engine(device,new TruckReader(mapName),keys);
int epoch=engine.Generation;
using var server=new LanLink(IPAddress.Loopback,engine,port:0);
using var phone=new UdpClient(new IPEndPoint(IPAddress.Loopback,0));
phone.Connect(server.Address);
byte[] key=Convert.FromHexString(server.Code);
Check(server.Payload==$"ETS2W1|127.0.0.1|{server.Code}" && key.Length==16,"pairing text and key");
uint token=0;
ushort seq=120;
byte[] Frame(bool drive,byte arm,byte throttle=0)
{
    var b=new byte[20];
    b[0]=0x51; b[1]=(byte)(drive ? 1:0);
    BinaryPrimitives.WriteUInt16LittleEndian(b.AsSpan(2),++seq);
    BinaryPrimitives.WriteUInt32LittleEndian(b.AsSpan(4),token);
    b[10]=throttle; b[19]=arm;
    return b;
}
async Task<byte[]> Exchange(byte[] frame)
{
    // Wi-Fi replies are rate-limited. Keep the gap well below the watchdog.
    await Task.Delay(55);
    Publish(6,false);
    await phone.SendAsync(Wire.Sign(frame,key));
    using var limit=new CancellationTokenSource(1800);
    var response=await phone.ReceiveAsync(limit.Token);
    if(!Wire.Authenticate(response.Buffer,key) || response.Buffer[0]!=0x52)
        throw new Exception("bad feedback");
    return response.Buffer;
}
await phone.SendAsync(Frame(false,0));
await phone.SendAsync(Wire.Sign(Frame(false,0),new byte[16]));
await Task.Delay(80);
Check(phone.Available==0 && engine.Inspect().Peer==null,"unsigned and wrong-key UDP ignored");
var hello=await Exchange(Frame(false,0));
token=BinaryPrimitives.ReadUInt32LittleEndian(hello.AsSpan(4));
Check(token!=0 && (hello[1]&16)==0,"server challenge");
var idle=await Exchange(Frame(false,0));
Check((idle[1]&19)==18 && BinaryPrimitives.ReadUInt16LittleEndian(idle.AsSpan(8))==900 && idle[10]==254,
    "UDP acknowledgement carries simulated game data");
var denied=await Exchange(Frame(true,1));
Check((denied[1]&12)==8 && !device.Ready,"arming denied until receiver enables output");
engine.Enable();
await Exchange(Frame(false,1));
var armed=await Exchange(Frame(true,2));
Check((armed[1]&13)==5 && device.Current==Output.Idle,"explicit arming with neutral inputs");
Check((armed[1]&32)!=0,"receiver advertises keyboard support");
var tapped=Frame(true,2);
BinaryPrimitives.WriteUInt32LittleEndian(tapped.AsSpan(14),1u<<10);
await Exchange(tapped);
await Exchange(Frame(true,2));
Check(device.Current.Buttons==0 && engine.Inspect().RecentButtons==1u<<10,
    "released horn remains visible in diagnostics without holding the input");
var keyed=Frame(true,2);
keyed[1]=27;
var blockedKeys=await Exchange(keyed);
Check((blockedKeys[1]&64)!=0 && keys.Events.IsEmpty,"no Enter or view outside the foreground game");
keys.Focused=true;
await Exchange(keyed);
Check(keys.Events.IsEmpty,"focus recovery does not replay a held interaction");
await Exchange(Frame(true,2));
var press=Frame(true,2,125);
press[1]=27;
await Exchange(press);
Check(keys.Events.SequenceEqual(new[]{28,73}) && device.Current.Y>15000,"Enter and Num9 while using the accelerator");
var held=Frame(true,2,125);held[1]=27;
await Exchange(held);
Check(keys.Events.Count==2,"held buttons do not repeat keyboard events");
keys.Focused=false;
await WaitFor(()=>keys.Events.Count==4,"focus loss releases Enter and Num9");
Check(keys.Events.SequenceEqual(new[]{28,73,-28,-73}),"release only keys pressed by receiver");
keys.Focused=true;
await Exchange(Frame(true,2));
ushort[] physical=[0x4B,0x4C,0x4D,0x47,0x48,0x49];
for(int i=0;i<6;i++)
    Check(CabKeyOutput.Scan((CabView)(i+1))==physical[i],$"cabin position uses keypad {i+4}");
byte[] active=Frame(true,2,240);
active[1]=3;
BinaryPrimitives.WriteInt16LittleEndian(active.AsSpan(8),-16384);
active[11]=33; active[12]=110; active[13]=221; active[15]=4; active[18]=1;
await Exchange(active);
var result=device.Current;
Check(result.X==8192 && result.Y>30000 && result.Z>4096 && result.Rx>20000 && result.Ry<15000
    && result.Buttons==0x80000400,"wire to five axes, horn and view reset");
await WaitFor(()=>device.Current.Buttons==1024,"view reset releases independently");
await WaitFor(()=>device.Current==Output.Idle && engine.Inspect().Peer==null,"silence releases every control");
Check(engine.Inspect().RecentButtons==0,"disconnect clears recent key diagnostics");
Check(keys.Events.ToArray()[^1]==-28,"timeout releases interaction key");
var old=await Exchange(active);
var newToken=BinaryPrimitives.ReadUInt32LittleEndian(old.AsSpan(4));
Check((old[1]&20)==0 && newToken!=token && device.Current==Output.Idle,"stale throttle cannot resume");
token=newToken;
await Exchange(Frame(false,2));
await Exchange(Frame(true,3));
var viewHeld=Frame(true,3,145);viewHeld[1]=9;
await Exchange(viewHeld);
engine.EmergencyStop();
Check(device.Current==Output.Idle && !engine.Inspect().Driving,"emergency stop writes neutral immediately");
Check(keys.Events.ToArray()[^1]==-76,"emergency stop releases Num5");
var blocked=await Exchange(Frame(true,3,250));
Check((blocked[1]&12)==8 && device.Current==Output.Idle,"held control cannot rearm");
engine.Disconnect();
Check(!engine.Receive(epoch,"old",Frame(false,3)) && engine.Reply(epoch)==null,"former transport cannot send or receive");
var next=engine.Generation;
token=BinaryPrimitives.ReadUInt32LittleEndian(engine.Reply(next)!.AsSpan(4));
engine.Receive(next,"BLE",Frame(false,3));
engine.Receive(next,"BLE",Frame(true,4));
engine.EmergencyStop(epoch);
Check(engine.Inspect().Driving,"late BLE disconnect cannot stop a new transport");
for(int i=0;i<31;i++)
{
    var pressButton=Frame(true,4);
    BinaryPrimitives.WriteUInt32LittleEndian(pressButton.AsSpan(14),1u<<i);
    engine.Receive(next,"BLE",pressButton);
    Check(device.Current.Buttons==1u<<i,$"button {i+1} reaches its individual vJoy bit for {TruckBindings.Actions[i]}");
    engine.Receive(next,"BLE",Frame(true,4));
    if(device.Current.Buttons!=0) throw new Exception("Button did not release");
}
device.FailWrites=true;
engine.Receive(next,"BLE",Frame(true,4,140));
Check(!engine.Inspect().Ready && !engine.Inspect().Driving,"output failure releases device");
Check(server.Health is { UdpIssue:null,TcpIssue:null },"no unexpected transport errors");

var wifi=new LanAdapter(IPAddress.Parse("10.21.1.3"),"WLAN",NetworkInterfaceType.Wireless80211,true,false,16);
var virtualIp=IPAddress.Parse("198.18.0.1");
var proxy=new LanAdapter(virtualIp,"Proxy",(NetworkInterfaceType)53,true,
    LanAdapter.IsVirtual((NetworkInterfaceType)53,"TUN",virtualIp),30);
var localOnly=wifi with { IP=IPAddress.Parse("192.168.137.1"),Name="Local",HasGateway=false };
var wired=new LanAdapter(IPAddress.Parse("192.168.50.50"),"Ethernet",NetworkInterfaceType.Ethernet,true,false,24);
var ranked=LanAdapter.Order([proxy,wired,localOnly,wifi,wifi,wifi with{IP=IPAddress.Loopback},wifi with{IP=IPAddress.Parse("169.254.3.2")}]);
Check(ranked.SequenceEqual(new[]{wifi,wired,localOnly,proxy}),"physical LAN prioritized over proxy, duplicates and link-local skipped");
Check(LanAdapter.Order([proxy,wired]).First()==wired && LanAdapter.Order([proxy]).Single()==proxy,
    "Ethernet stays usable and a virtual link can be selected manually");

// Run a separate TCP session on the same IPv4/port pair as the UDP listener.
// A corrupt or slow stream must not block a different phone or drop its input.
using var streamWheel=new MockDevice();
using var receiver=new Engine(streamWheel,new TruckReader(mapName),new MockKeyboard());
// Optional local diagnostic. Bind an ephemeral port on the recommended
// adapter and send test frames to that same local address, never to a peer.
var selfAddress=IPAddress.Loopback;
if(args.SequenceEqual(new[]{"--check-lan"}))
{
    var selected=LanAdapter.Available().FirstOrDefault()??throw new InvalidOperationException("No usable network adapter.");
    selfAddress=selected.IP;
    Console.WriteLine($"Local adapter self-test: {selected.Label}");
}
using var both=new LanLink(selfAddress,receiver,port:0);
byte[] streamKey=Convert.FromHexString(both.Code);
Check(both.Channels=="UDP + TCP" && both.Address.Port>0,"two Wi-Fi transports share the pairing address");
using var deadline=new CancellationTokenSource(TimeSpan.FromSeconds(12));
var ct=deadline.Token;
async Task<TcpClient> OpenStream()
{
    var connection=new TcpClient(AddressFamily.InterNetwork){NoDelay=true};
    await connection.ConnectAsync(both.Address,ct);
    return connection;
}
async Task<byte[]> ReadFeedback(NetworkStream stream)
{
    byte[] bytes=new byte[Wire.DatagramLength];
    await stream.ReadExactlyAsync(bytes,ct);
    if(!Wire.Authenticate(bytes,streamKey) || bytes[0]!=0x52) throw new Exception("bad stream feedback");
    return bytes;
}
using var stalled=await OpenStream();
await stalled.GetStream().WriteAsync(new byte[]{0x51,0},ct);
using(var wrong=await OpenStream())
{
    await wrong.GetStream().WriteAsync(Wire.Sign(Frame(false,0),new byte[16]),ct);
    await WaitFor(()=>both.Health.Invalid==1,"TCP rejects incorrect pairing code without closing listener");
    Check(receiver.Inspect().Peer==null && both.Health.Authenticated==0,"bad code never pairs");
}
receiver.Enable();
using(var tcpPhone=await OpenStream())
{
    var stream=tcpPhone.GetStream();
    token=0;
    var helloPacket=Wire.Sign(Frame(false,0),streamKey);
    await stream.WriteAsync(helloPacket.AsMemory(0,7),ct);
    await Task.Delay(20);
    Check(both.Health.Authenticated==0,"incomplete TCP packet held until complete");
    await stream.WriteAsync(helloPacket.AsMemory(7),ct);
    var challenge=await ReadFeedback(stream);
    token=BinaryPrimitives.ReadUInt32LittleEndian(challenge.AsSpan(4));
    Check(token!=0 && (challenge[1]&16)==0,"TCP response to split hello is an authenticated challenge");
    var ready=Wire.Sign(Frame(false,0),streamKey);
    var start=Wire.Sign(Frame(true,1),streamKey);
    await stream.WriteAsync(ready.Concat(start).ToArray(),ct);
    var linked=await ReadFeedback(stream);
    var driving=await ReadFeedback(stream);
    Check((linked[1]&16)!=0 && (driving[1]&4)!=0 && receiver.Inspect().Driving,
        "two coalesced TCP frames pair and arm in order");
    await stream.WriteAsync(Wire.Sign(Frame(true,1,195),streamKey),ct);
    await ReadFeedback(stream);
    Check(streamWheel.Current.Y>20000 && receiver.Inspect().Peer!.StartsWith("TCP "),"TCP control reaches vJoy output");
    using(var other=await OpenStream())
    {
        await other.GetStream().WriteAsync(Wire.Sign(Frame(false,0),streamKey),ct);
        Check(await other.GetStream().ReadAsync(new byte[1],ct)==0 && receiver.Inspect().Driving,
            "second stream cannot steal or release a live session");
    }
    Check(both.Health is { Invalid:1,Replies:4,Authenticated:5 },"diagnostics distinguish bad code, verified records and replies");
}
await WaitFor(()=>receiver.Inspect().Peer==null && streamWheel.Current==Output.Idle,"TCP close releases all output");
using(var oldPhone=new UdpClient(new IPEndPoint(selfAddress,0)))
{
    oldPhone.Connect(both.Address);
    token=0;
    await oldPhone.SendAsync(Wire.Sign(Frame(false,0),streamKey),ct);
    var back=await oldPhone.ReceiveAsync(ct);
    token=BinaryPrimitives.ReadUInt32LittleEndian(back.Buffer.AsSpan(4));
    await Task.Delay(50);
    await oldPhone.SendAsync(Wire.Sign(Frame(false,0),streamKey),ct);
    var response=await oldPhone.ReceiveAsync(ct);
    Check(Wire.Authenticate(response.Buffer,streamKey) && (response.Buffer[1]&16)!=0 && both.Health.Datagrams==2,
        "a UDP-only phone can reconnect after TCP");
}
using(var reserved=new TcpListener(IPAddress.Loopback,0))
{
    reserved.Server.ExclusiveAddressUse=true;
    reserved.Start();
    using var udpOnly=new LanLink(IPAddress.Loopback,receiver,((IPEndPoint)reserved.LocalEndpoint).Port);
    Check(udpOnly.Channels=="UDP" && udpOnly.Health.TcpIssue!=null,"occupied TCP port does not disable UDP");
}
using(var reserved=new UdpClient(AddressFamily.InterNetwork))
{
    reserved.ExclusiveAddressUse=true;
    reserved.Client.Bind(new IPEndPoint(IPAddress.Loopback,0));
    using var tcpOnly=new LanLink(IPAddress.Loopback,receiver,((IPEndPoint)reserved.Client.LocalEndPoint!).Port);
    Check(tcpOnly.Channels=="TCP" && tcpOnly.Health.UdpIssue!=null,"occupied UDP port does not disable TCP");
}

sealed class MockKeyboard:IGameKeyboard
{
    public volatile bool Focused;
    public bool GameFocused=>Focused;
    public readonly System.Collections.Concurrent.ConcurrentQueue<int> Events=new();
    public bool Set(ushort scanCode,bool down) { Events.Enqueue(down ? scanCode : -scanCode);return true; }
}
sealed class MockDevice:IWheelOutput
{
    private readonly object gate=new();
    private Output frame=Output.Idle;
    public Output Current {get {lock(gate) return frame;}}
    public bool Ready {get; private set;}
    public bool FailWrites {get; set;}
    public string Open() { Ready=true; return "mock"; }
    public bool Write(Output value) {lock(gate) {if(FailWrites) return false;frame=value;return true;}}
    public void Dispose() {Ready=false;lock(gate) frame=Output.Idle;}
}
static class Native
{
    [DllImport("kernel32.dll")] public static extern ulong GetTickCount64();
}
