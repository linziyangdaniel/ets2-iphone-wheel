using Wheel.Core;

static void Check(bool test, string name)
{
    if (!test) throw new Exception("FAIL " + name);
    Console.WriteLine("PASS " + name);
}
var f = Convert.FromHexString("5101FEFF7856341200C080FF7F81341200000603");
Check(InputFrame.TryRead(f,out var a) && a == new InputFrame(65534,0x12345678,true,-16384,128,255,127,-127,0x1234,6,3), "control bytes shared with Swift");
Check(!InputFrame.TryRead(f.AsSpan(1),out _) && !InputFrame.TryRead(new byte[20],out _),"bad frames");
foreach (byte mode in new byte[] {2,4,14,28,29,31,32,255})
{
    var invalid=(byte[])f.Clone(); invalid[1]=mode;
    Check(!InputFrame.TryRead(invalid,out _),$"reject invalid cabin command {mode}");
}
var cabin=(byte[])f.Clone();
for(byte view=1;view<=6;view++)
{
    cabin[1]=(byte)(3+view*4);
    Check(InputFrame.TryRead(cabin,out var c) && c.Drive && c.Keys==new CabKeys(true,(CabView)view)
          && Output.From(c,false)==Output.From(a,false),$"Swift Enter plus Num {view+3} leaves vJoy unchanged");
}
byte[] key = Convert.FromHexString("00112233445566778899AABBCCDDEEFF");
var signed = Wire.Sign(f,key);
Check(Convert.ToHexString(signed.AsSpan(20))=="44491E45A299917B14D6698277FE089186AE1622AB748ABE79EE25AA340D2CF8","authenticated packet shared with Swift");
Check(Wire.Authenticate(signed,key),"pairing authentication");
signed[5] ^= 0x80;
Check(!Wire.Authenticate(signed,key) && !Wire.Authenticate(f,key),"corrupt or unsigned data");
var o = Output.From(a,false);
Check(o.X == 8192 && o.Y is > 16400 and < 16500 && o.Z==32768 && o.Rx==32768 && o.Ry==1 && o.Buttons==0x1234,"five independent axes");
var session = new Session();
var idle = new InputFrame(65533,session.Token,false,0,0,0,0,0,0,0,0);
var arm = idle with { Sequence=65534, Drive=true, ArmEvent=1 };
var control = a with { Sequence=65535, Session=session.Token, ArmEvent=1, CenterEvent=1 };
Check(!session.Receive("pc",idle with { Session=0 },0,true),"unknown session");
Check(session.Receive("pc",idle,0,true) && session.Receive("pc",arm,10,true) && session.Driving,"calibrated neutral arm");
Check(!session.Receive("other",control,15,true),"only one phone");
Check(session.Receive("pc",control,20,true) && session.Current(20).Buttons==0x80001234,"center pulse");
Check(!session.Receive("pc",control,21,true) && !session.Receive("pc",arm,21,true),"duplicate & reordered packets");
Check(session.Receive("pc",control with {Sequence=0},30,true) && session.Current(160).Buttons==0x1234,"wrap and pulse release");
Check(session.Current(330)==Output.Idle && !session.Driving && session.Peer==null,"300 ms failsafe");
Check(!session.Receive("pc",control,340,true),"old throttle after reconnect");
Check(session.Receive("pc",control with {Session=session.Token},350,true) && !session.Driving && session.Rearm,"drive requires neutral handshake");
session.Reset();
idle=idle with { Session=session.Token };
session.Receive("pc",idle,500,true);
session.Receive("pc",arm with {Session=session.Token,Throttle=1},501,true);
Check(session.Rearm && session.Current(501)==Output.Idle,"reject non-neutral start");
session.Reset();
session.Receive("pc",idle with {Session=session.Token},600,true);
session.Receive("pc",arm with {Session=session.Token,Keys=new(true,CabView.Left)},601,true);
Check(!session.Driving && session.Rearm,"reject keyboard input during calibration");
Check(((Status)session.Reply(true,default,true)[1]).HasFlag(Status.CabKeys|Status.KeyBlocked),"capability and blocked indicators");
var tel = new Telemetry();
var s = new Sample(1000,63,25,9,3,30,-12,0,0,0,0,0,false);
var t = tel.Update(s,1001);
Check(t.SpeedTenths==900 && t.Live && t.Gear==9,"speed, gear");
var reply = Wire.Feedback(Status.Device|Status.Linked,5,0x12345678,t);
Check(Convert.ToHexString(reply)=="52130500785634128403090300000000B80B50FB","dashboard bytes shared with Swift");
var bump = tel.Update(s with { Time=1010,Left=.026f },1011);
var hit = tel.Update(s with { Time=1020,Az=29 },1021);
Check(bump.BumpId==1 && bump.Bump>0 && hit.ImpactId==1 && hit.Impact>0,"separate suspension and impact");
Check(!tel.Update(s,1600).Live && !tel.Update(s with { Paused=true },1025).Live,"stale and paused data");
BindingChecks.Run(Check);
