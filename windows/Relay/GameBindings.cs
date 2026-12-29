using System.Diagnostics;
using System.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Wheel.Core;

namespace WheelRelay;

public sealed partial class MainWindow
{
    private static bool GameRunning()
    {
        var games=Process.GetProcessesByName("eurotrucks2");
        foreach(var game in games) game.Dispose();
        return games.Length!=0;
    }

    private static string ProfileLabel(FileInfo file)
    {
        var profile=file.Directory!;
        string name=profile.Name;
        try
        {
            var text=new UTF8Encoding(false,true).GetString(Convert.FromHexString(name));
            if(text.Length>0 && !text.Any(char.IsControl)) name=text;
        }
        catch(FormatException){}
        catch(DecoderFallbackException){}
        var kind=profile.Parent!.Name=="steam_profiles"?"Steam":"本地";
        return $"{name}   ·   {kind}   ·   {file.LastWriteTime:yyyy-MM-dd HH:mm}";
    }

    // Only the two active profile folders are candidates. Never pick a version
    // backup, another game's account or a linked directory by accident.
    private static IEnumerable<FileInfo> ActiveControls(string home)
    {
        foreach(string kind in new[]{"steam_profiles","profiles"})
        {
            var root=new DirectoryInfo(Path.Combine(home,kind));
            if(!root.Exists || root.Attributes.HasFlag(FileAttributes.ReparsePoint)) continue;
            foreach(var profile in root.EnumerateDirectories())
            {
                if(profile.Attributes.HasFlag(FileAttributes.ReparsePoint)) continue;
                var settings=new FileInfo(Path.Combine(profile.FullName,"controls.sii"));
                if(settings.Exists && !settings.Attributes.HasFlag(FileAttributes.ReparsePoint))
                    yield return settings;
            }
        }
    }

    private static string BindingSummary(string profile,TruckBindings plan)
    {
        static string Describe(string conflict)
        {
            var items=conflict.Split(" · ");
            var label=items[1] switch {
                "drive"=>"前进挡","reverse"=>"倒挡","gearsel1tgl"=>"切换挡位组",
                var name when name.StartsWith("gear") && int.TryParse(name[4..],out var gear)=>$"{gear} 挡",
                _=>items[1]
            };
            return $"{items[0]} 号 · {label}";
        }
        var conflicts=plan.Conflicts.Count==0?"没有冲突。":
            $"将移除 {plan.Conflicts.Count} 处与这些编号冲突的 vJoy 绑定。\n"+string.Join("，",plan.Conflicts.Select(Describe));
        return profile+"\n\n"+
            $"将为 vJoy（{plan.Alias}）补齐 {plan.Added} 个按钮。1 至 31 号使用手机默认功能，32 号用于回正。\n\n"+
            conflicts+"\n\n"+
            "原键盘、方向盘、踏板和视角轴会保留。若在手机上改过按钮编号，请按自定义编号在游戏里绑定。\n\n"+
            "将先在原档案内备份 controls.sii，再写入按键。";
    }

    private async void BindGameKeys(object sender,RoutedEventArgs args)
    {
        BindKeysButton.IsEnabled=false;
        try
        {
            if(GameRunning()) throw new InvalidOperationException("请先完全退出欧卡，防止退出游戏时覆盖刚写入的设置。");
            var home=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),"Euro Truck Simulator 2");
            var profiles=ActiveControls(home).OrderByDescending(f=>f.LastWriteTimeUtc).ToArray();
            if(profiles.Length==0) throw new InvalidOperationException("未找到欧卡档案。请在游戏中选择 vJoy Device，进入驾驶室并退出游戏。");
            int index=0;
            if(profiles.Length>1)
            {
                var picker=new ComboBox {Header="只修改所选档案",HorizontalAlignment=HorizontalAlignment.Stretch};
                foreach(var profile in profiles) picker.Items.Add(ProfileLabel(profile));
                if(await Prompt("选择欧卡档案",picker,"检查按键")!=ContentDialogResult.Primary || closed) return;
                index=picker.SelectedIndex;
                if(index<0) throw new InvalidOperationException("未选择档案，没有写入任何设置。");
            }
            var selected=profiles[index];
            var logPath=Path.Combine(home,"game.log.txt");
            if(!File.Exists(logPath)) throw new InvalidOperationException("找不到游戏日志。请启用 vJoy 并重新运行一次欧卡，再退出游戏。");
            var plan=TruckBindings.Read(selected.FullName,File.ReadAllText(logPath));
            string label=ProfileLabel(selected);
            if(!plan.Changed)
            {
                await Prompt("按键已绑定",label+"\n\n32 个按钮均与掌舵的默认编号一致，未改动文件。若手机上修改过编号，请在游戏中核对对应绑定。");
                return;
            }
            var details=new TextBlock {Text=BindingSummary(label,plan),TextWrapping=TextWrapping.Wrap,IsTextSelectionEnabled=true};
            var content=new ScrollViewer {Content=details,MaxHeight=340};
            if(await Prompt("绑定欧卡按键",content,"备份并绑定")!=ContentDialogResult.Primary || closed) return;
            if(!ActiveControls(home).Any(f=>f.FullName==selected.FullName))
                throw new InvalidOperationException("档案位置已变化，请重新选择。");
            string backup=plan.Save(selected.FullName,GameRunning);
            await Prompt("已绑定 32 个按钮",new TextBlock {
                Text="重新启动欧卡并载入这个档案。可在停车时试一下双闪和喇叭。\n\n如需还原，请退出游戏后用下面的备份替换同目录下的 controls.sii。\n\n"+backup,
                TextWrapping=TextWrapping.Wrap,IsTextSelectionEnabled=true
            });
        }
        catch(Exception ex)
        {
            if(!closed) await Prompt("欧卡按键设置",ex.Message);
        }
        finally { if(!closed) BindKeysButton.IsEnabled=true; }
    }
}
