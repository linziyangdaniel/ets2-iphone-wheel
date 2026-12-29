using System.Text;
using System.Text.RegularExpressions;

namespace Wheel.Core;

/// A preview of a specific ETS2 controls.sii. Only the vJoy device confirmed by
/// the game's DirectInput log can be changed. No axes or game saves are edited.
public sealed class TruckBindings
{
    // The index + 1 is the iPhone's default vJoy number. 32 is the separate
    // camera-centering pulse. "cruiectrl" is the identifier used by ETS2.
    public static IReadOnlyList<string> Actions {get;} = Array.AsReadOnly<string>([
        "lblinker","hblight","light","flasher4way","wipers","camcycle","rblinker",
        "geardown","cruiectrldec","cruiectrl","horn","parkingbrake","cruiectrlinc","gearup",
        "engine","motorbrake","retarderdown","retarderup","cruiectrlres","beacon",
        "airhorn","attach","diflock","liftaxle","advzoomout","navmap","showmirrors",
        "pause","wipersback","lwinopen","lwinclose","lookpos1"
    ]);

    const string DeviceGuid=@"\{[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}\}";
    const string GuidPair=DeviceGuid+@"\|"+DeviceGuid;
    static readonly Regex LogEntry=new(@"(?im)\[di8\]\s+Initializing device 'vJoy Device' as '(?<id>"+GuidPair+@")'");
    static readonly Regex Device=new(@"^device (?<alias>joy[2-6]?) `di8\.'(?<id>"+GuidPair+@")'`$");
    static readonly Regex Row=new("^\\s*config_lines\\[(\\d+)\\]\\s*:\\s*\"([^\"\\r\\n]*)\"\\s*$");
    static readonly Regex Mix=new(@"^mix (\w+) `([^`]*)`$");
    static readonly Regex SimpleTerm=new(@"^(?:[01]|\w+(?:\.\w+)+(?:\?0)?)$");
    static readonly UTF8Encoding Utf8=new(false,true);
    private readonly string original;
    public string Updated {get;}
    public string Alias {get;}
    public IReadOnlyList<string> Conflicts {get;}
    public int Added {get;}
    public bool Changed=>original!=Updated;

    public TruckBindings(string controls,string gameLog)
    {
        original=controls;
        if(!controls.TrimStart('\uFEFF').StartsWith("SiiNunit",StringComparison.Ordinal) ||
            !Regex.IsMatch(controls,@"(?m)^\s*input_config\s*:"))
            throw new InvalidDataException("不是可识别的欧卡 controls.sii 文件。");
        var count=Regex.Match(controls,@"(?m)^\s*config_lines:\s*(\d+)\s*$");
        if(!int.TryParse(count.Groups[1].Value,out int expected) || expected<1)
            throw new InvalidDataException("欧卡按键配置缺少行数。");
        var ids=LogEntry.Matches(gameLog).Select(m=>m.Groups["id"].Value).ToHashSet(StringComparer.OrdinalIgnoreCase);
        if(ids.Count!=1)
            throw new InvalidDataException("无法从游戏日志确认唯一的 vJoy 设备。请启用 vJoy，在欧卡中选择它，进入驾驶室后退出游戏再试。");

        // Keep CRLF, any UTF-8 BOM, comments and all unrelated lines verbatim.
        string[] lines=controls.Split('\n');
        var rows=new List<(int Index,Group Text)>();
        var devices=new List<string>();
        for(int i=0;i<lines.Length;i++)
        {
            var match=Row.Match(lines[i]);
            if(!match.Success) continue;
            if(!int.TryParse(match.Groups[1].Value,out var index) || index!=rows.Count)
                throw new InvalidDataException("配置条目顺序异常，已停止写入。");
            var value=match.Groups[2];
            rows.Add((i,value));
            var device=Device.Match(value.Value);
            if(device.Success && ids.Contains(device.Groups["id"].Value)) devices.Add(device.Groups["alias"].Value);
        }
        if(rows.Count!=expected) throw new InvalidDataException("配置条目不完整，已停止写入。");
        if(devices.Count!=1 || rows.Count(r=>r.Text.Value.StartsWith("device "+devices[0]+" ",StringComparison.Ordinal))!=1)
            throw new InvalidDataException("这个档案没有选择日志中的 vJoy。请先在欧卡的控制设置中选择 vJoy Device，再退出游戏。");
        Alias=devices[0];
        var button=new Regex(@"(?<![\w.])"+Alias+@"\.b([1-9]\d*)(?:\?0)?(?![\w.?])");
        var assigned=Actions.Select((a,i)=>(a,number:i+1)).ToDictionary(x=>x.a,x=>x.number);
        var seen=new HashSet<string>();
        var conflicts=new List<string>();
        int added=0;
        foreach(var (index,row) in rows)
        {
            var mix=Mix.Match(row.Value);
            if(!mix.Success)
            {
                if(button.IsMatch(row.Value))
                    throw new InvalidDataException("发现不支持的自定义 vJoy 输入，请先在欧卡中检查按键。");
                continue;
            }
            string name=mix.Groups[1].Value;
            var expression=mix.Groups[2];
            assigned.TryGetValue(name,out int target);
            if(target>0 && !seen.Add(name)) throw new InvalidDataException($"配置中有重复的 {name} 条目。");
            if(target==0 && !button.IsMatch(expression.Value)) continue;
            bool present=false,changed=false;
            var kept=new List<string>();
            var parts=expression.Value.Split('|',StringSplitOptions.TrimEntries);
            foreach(var term in parts)
            {
                var match=button.Match(term);
                if(!match.Success || !int.TryParse(match.Groups[1].Value,out int number) || number>32)
                {
                    if(term.Length>0) kept.Add(term);
                    continue;
                }
                if(match.Value!=term)
                    throw new InvalidDataException($"「{name}」使用组合按键，为保护自定义设置，请先在游戏中解除该 vJoy 组合。");
                if(number==target && !present)
                {
                    kept.Add(term);
                    present=true;
                }
                else
                {
                    conflicts.Add($"{number} · {name}");
                    changed=true;
                }
            }
            if(target>0 && !present)
            {
                var semantic=kept.FindIndex(s=>s.StartsWith("semantical.",StringComparison.Ordinal));
                kept.Insert(semantic<0?kept.Count:semantic,$"{Alias}.b{target}?0");
                added++;
                changed=true;
            }
            if(!changed) continue;
            // A raw DirectInput identifier may itself contain a pipe. Only
            // rebuild a flat list of ordinary aliases joined by single ORs.
            if(expression.Length!=0 && parts.Any(term=>!SimpleTerm.IsMatch(term)))
                throw new InvalidDataException($"「{name}」含有复杂表达式，为保护自定义设置，未改动配置。");
            int offset=row.Index+expression.Index;
            lines[index]=lines[index].Remove(offset,expression.Length).Insert(offset,string.Join(" | ",kept));
        }
        if(seen.Count!=Actions.Count)
            throw new InvalidDataException("游戏配置缺少按键项目（"+string.Join("、",Actions.Except(seen))+"），未写入。");
        Updated=string.Join('\n',lines);
        Added=added;
        Conflicts=conflicts.AsReadOnly();
    }

    public static TruckBindings Read(string path,string log)
    {
        return new(Utf8.GetString(File.ReadAllBytes(path)),log);
    }

    public string Save(string path,Func<bool> gameRunning)
    {
        if(!Changed) throw new InvalidOperationException("按键已经绑定，无需重复写入。");
        if(!string.Equals(Path.GetFileName(path),"controls.sii",StringComparison.OrdinalIgnoreCase) ||
            File.GetAttributes(path).HasFlag(FileAttributes.ReparsePoint))
            throw new InvalidOperationException("请使用原始档案中的 controls.sii 文件。");
        if(gameRunning()) throw new InvalidOperationException("请先完全退出欧卡，再写入按键。");
        var before=Utf8.GetBytes(original);
        var next=Utf8.GetBytes(Updated);
        var stamp=DateTime.Now.ToString("yyyyMMdd-HHmmss-fff");
        var backup=path+".wheel-"+stamp+".bak";
        string temp=path+"."+Guid.NewGuid().ToString("N")+".tmp";
        bool created=false;
        try
        {
            using(var file=new FileStream(temp,FileMode.CreateNew,FileAccess.Write,FileShare.None))
            {
                created=true;
                file.Write(next);
                file.Flush(true);
            }
            if(gameRunning()) throw new InvalidOperationException("游戏正在运行，请退出后重试。");
            if(!File.ReadAllBytes(path).AsSpan().SequenceEqual(before))
                throw new InvalidOperationException("配置在预览后发生了变化，请重新检查。");
            if(File.Exists(backup)) throw new IOException("已有同名备份，请重试。");
            File.Replace(temp,path,backup);
            if(!File.ReadAllBytes(backup).AsSpan().SequenceEqual(before) ||
                !File.ReadAllBytes(path).AsSpan().SequenceEqual(next))
                throw new IOException($"检测到其他程序改写了配置，请检查备份文件 {backup}");
            return backup;
        }
        finally { if(created && File.Exists(temp)) File.Delete(temp); }
    }
}
