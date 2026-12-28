using System.Buffers.Binary;
using System.Diagnostics;
using System.IO.MemoryMappedFiles;
using System.Net;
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
var errors=new System.Collections.Concurrent.ConcurrentQueue<string>();
using var server=new LanLink(IPAddress.Loopback,engine,errors.Enqueue,port:0);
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
device.FailWrites=true;
engine.Receive(next,"BLE",Frame(true,4,140));
Check(!engine.Inspect().Ready && !engine.Inspect().Driving,"output failure releases device");
Check(errors.IsEmpty,"no unexpected transport errors");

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
