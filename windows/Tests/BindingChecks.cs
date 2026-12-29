using System.Text;
using System.Text.RegularExpressions;
using Wheel.Core;

static class BindingChecks
{
    const string Joy="{11111111-1111-1111-1111-111111111111}|{22222222-2222-2222-2222-222222222222}";
    const string Other="{33333333-3333-3333-3333-333333333333}|{44444444-4444-4444-4444-444444444444}";
    const string Log="[di8] Initializing device 'vJoy Device' as '"+Joy+"'";
    static string Fixture()
    {
        string[] rows=[
            $"device joy `di8.'{Other}'`",$"device joy2 `di8.'{Joy}'`",
            "input j_steer `joy2.x`","input j_throttle `joy2.y`","input j_brake `joy2.z`",
            "input j_look_ud `joy2.ry`","input j_look_lr `joy2.rx`",
            "mix activate `keyboard.enter?0 | semantical.activate?0`",
            "mix lookpos5 `keyboard.num4?0 | semantical.lookpos5?0`",
            "mix drive `joy2.b11?0 | semantical.drive?0`",
            "mix gear4 `joy.b4?0 | joy2.b11?0 | semantical.gear4?0`",
            "mix gearsel1tgl `joy2.b1?0 | semantical.gearsel1tgl?0`",
            "mix gear7 `joy2.b14?0 | joy2.b33?0 | semantical.gear7?0`",
            ..TruckBindings.Actions.Select(name=>name switch {
                "horn"=>"mix horn `keyboard.h?0 | joy.b11?0 | semantical.horn?0`",
                "light"=>"mix light `keyboard.l?0 | joy2.b3?0 | semantical.light?0`",
                "lookpos1"=>"mix lookpos1 `keyboard.num5?0 | semantical.lookpos1?0`",
                _=>$"mix {name} `semantical.{name}?0`"
            })
        ];
        return $"SiiNunit\r\n{{\r\ninput_config : _nameless.test {{\r\n version: 32\r\n config_lines: {rows.Length}\r\n"+
            string.Concat(rows.Select((row,i)=>$" config_lines[{i}]: \"{row}\"\r\n"))+"}\r\n}\r\n";
    }

    public static void Run(Action<bool,string> check)
    {
        string old=Fixture();
        var plan=new TruckBindings(old,Log);
        string result=plan.Updated;
        check(plan.Alias=="joy2" && plan.Added==31 && plan.Conflicts.Count==4,"identify vJoy by log, not slot order, and count conflicting shifter bindings");
        check(result.Contains("mix drive `semantical.drive?0`") &&
              result.Contains("mix gear4 `joy.b4?0 | semantical.gear4?0`") &&
              result.Contains("mix gear7 `joy2.b33?0 | semantical.gear7?0`"),"only remove conflicting assignments from vJoy 1-32");
        check(result.Contains("mix horn `keyboard.h?0 | joy.b11?0 | joy2.b11?0 | semantical.horn?0`") &&
              result.Contains("mix lookpos1 `keyboard.num5?0 | joy2.b32?0 | semantical.lookpos1?0`"),
              "retain original horn, other joystick and Num5");
        var invariant=old.Split("\r\n").Where(l=>l.Contains("input j_") || l.Contains("mix activate") || l.Contains("mix lookpos5") || l.Contains("mix light "));
        check(invariant.All(result.Contains) && !result.Replace("\r\n","").Contains('\n'),"unchanged pedal, steering, camera, Enter, correct binding and line endings");
        string[] expected=("lblinker hblight light flasher4way wipers camcycle rblinker geardown cruiectrldec cruiectrl "+
            "horn parkingbrake cruiectrlinc gearup engine motorbrake retarderdown retarderup cruiectrlres beacon "+
            "airhorn attach diflock liftaxle advzoomout navmap showmirrors pause wipersback lwinopen lwinclose lookpos1").Split(' ');
        check(expected.Select((name,i)=>Regex.IsMatch(result,$@"mix {name} `[^`]*\bjoy2\.b{i+1}\?0\b") &&
            Regex.Matches(result,$@"\bjoy2\.b{i+1}\?0\b").Count==1).All(b=>b),"all 32 default actions have exactly one matching game binding");
        check(!new TruckBindings(result,Log).Changed,"reapplying identical settings changes nothing");
        void Reject(string data,string log,string reason)
        {
            try { _=new TruckBindings(data,log); }
            catch(InvalidDataException){check(true,reason);return;}
            check(false,reason);
        }
        Reject(old,"","reject missing vJoy evidence");
        Reject(old.Replace(Joy,Other),Log,"reject another physical controller");
        Reject(old,Log+"\n"+Log.Replace(Joy,Other),"reject ambiguous device log");
        Reject(old.Replace("mix wipers ","mix no_wiper "),Log,"reject incomplete game profiles");
        Reject(old.Replace("joy2.b11?0","modifier(ctrl_only, joy2.b11?0)"),Log,"never break a customized input expression");
        Reject(old.Replace("keyboard.h?0",$"di8.'{Other}'.b3?0"),Log,"never split a raw controller GUID at the pipe");
        Reject(old.Replace("keyboard.h?0","keyboard.h?0 || keyboard.n?0"),Log,"preserve custom expression precedence");
        Reject(old.Replace("device joy ","device joy2 "),Log,"reject reused joystick aliases");
        Reject(old.Replace("config_lines[6]","config_lines[7]"),Log,"reject damaged configuration rows");
        string folder=Directory.CreateTempSubdirectory("Wheel-test-").FullName;
        string path=Path.Combine(folder,"controls.sii");
        try
        {
            File.WriteAllText(path,old,new UTF8Encoding(true));
            byte[] before=File.ReadAllBytes(path);
            var preview=TruckBindings.Read(path,Log);
            int queries=0;
            bool stopped=false;
            try {preview.Save(path,()=>++queries==2);}
            catch(InvalidOperationException){stopped=true;}
            check(stopped && File.ReadAllBytes(path).SequenceEqual(before) && Directory.GetFiles(folder).Length==1,"game starting during preparation cancels without changing files");
            File.AppendAllText(path,"\r\n");
            bool stale=false;
            try {preview.Save(path,()=>false);}
            catch(InvalidOperationException){stale=true;}
            check(stale && File.ReadAllText(path)==old+"\r\n","changed profile invalidates the preview");
            File.WriteAllBytes(path,before);
            string backup=preview.Save(path,()=>false);
            check(File.ReadAllBytes(backup).SequenceEqual(before) && File.ReadAllText(path)==result &&
                  File.ReadAllBytes(path).Take(3).SequenceEqual(Encoding.UTF8.GetPreamble()) &&
                  !TruckBindings.Read(path,Log).Changed,"save atomically, preserve BOM, reread and verify exact original backup");
        }
        finally {Directory.Delete(folder,true);}
    }
}
