# 掌舵 · ETS2 iPhone Wheel

[![iPhone](https://github.com/linziyangdaniel/ets2-iphone-wheel/actions/workflows/ios.yml/badge.svg)](https://github.com/linziyangdaniel/ets2-iphone-wheel/actions/workflows/ios.yml)
[![Windows](https://github.com/linziyangdaniel/ets2-iphone-wheel/actions/workflows/windows.yml/badge.svg)](https://github.com/linziyangdaniel/ets2-iphone-wheel/actions/workflows/windows.yml)

横握 iPhone 像方向盘一样转动，控制 Windows 版《欧洲卡车模拟 2》。左手刹车，右手油门，在仪表上滑动即可环视驾驶室。Wi-Fi 和低功耗蓝牙均可独立传输操作与车辆数据。

## 下载安装

登录 GitHub，在下表相应工作流中打开最近一次**成功**的 main 构建，从页面底部的 **Artifacts** 下载。iPhone 0.2.3 修复了开关按下后需要多点一次才能关闭的问题。使用 Windows 0.2.2 或已配置按键的 0.2.1 时，只需更新手机，无需重新绑定。

| 设备 | 下载入口 | 解压后使用 |
| --- | --- | --- |
| iPhone（iOS 17 或更高） | [iPhone 构建](https://github.com/linziyangdaniel/ets2-iphone-wheel/actions/workflows/ios.yml) → `Wheel-iPhone-unsigned` | 将 `Wheel-unsigned.ipa` 交给自己的签名工具签名并安装。 |
| Windows 10 2004 或更高（x64） | [Windows 构建](https://github.com/linziyangdaniel/ets2-iphone-wheel/actions/workflows/windows.yml) → `Wheel-Windows-x64` | 完整解压，打开 `receiver\WheelRelay.exe`。配套 DLL 位于 `plugin` 目录。 |

GitHub 构建产物保留 14 天。过期后，有权限的仓库成员可以在对应工作流中点击 **Run workflow** 重新生成。真机 IPA 不含个人签名或描述文件，构建无需上传 Apple 账号、私钥或证书。

要等待某次公开构建，在 PowerShell 7 中运行 `./tools/Wait-GitHubRun.ps1 -RunId 构建编号`。编号取自构建页面网址 `/actions/runs/` 后的数字。脚本在前台运行，按 GitHub 返回的剩余请求额度调整间隔，只报告状态变化，收到最终结果后退出。成功返回 0，构建失败或取消返回 1，等待超时返回 2。默认等待上限为 180 分钟，可用 `-TimeoutMinutes` 调整。按 Ctrl+C 可随时停止等待，不会取消远端构建。

## 第一次开车

1. 安装 [vJoy 2.2.2.0](https://github.com/BrunnerInnovation/vJoy/releases/tag/v2.2.2.0)。设备 1 需要 X、Y、Z、Rx、Ry 和至少 32 个按钮。打开接收器，点「启用 vJoy」。
2. 退出游戏，点「安装遥测插件」并选择 `bin\win_x64\eurotrucks2.exe`。插件负责仪表和路感，基本操控可单独使用。
3. **Wi-Fi** 下，在电脑选择实际连接手机所在局域网的 WLAN 或以太网，手机点「连接电脑」扫码。两端使用 0.2.1 或更高版本时优先走 UDP，未收到回复会尝试 TCP。**蓝牙** 下，在手机开始广播，电脑搜索并连接，在两端核对系统配对请求。两种方式任选其一。
4. 横握手机，屏幕朝向自己，点「校准并开始」。先观察接收器上的转向和踏板。游戏中绑定 X 转向、Y 油门、Z 刹车、Rx 水平环视、Ry 垂直环视，以及按钮 32 驾驶室向前看。
5. 载入驾驶档案后完全退出游戏。在 Windows 接收器点「绑定欧卡按键」，核对档案和冲突后选「备份并绑定」。重新进游戏，停车测试双闪、雨刷、喇叭和转向灯。使用自定义编号时请在游戏里手动绑定。详见 **[中文安装和绑定指南](docs/Windows.md)**。

如果踏板和视角正常、其他按键没反应，点按手机上的双闪并查看 Windows 驾驶面板。显示「最近按键 4」说明编号已送到 vJoy。游戏还需要把这个编号绑定到双闪。接收器会对照游戏日志识别 vJoy，避免改动其他控制器。

## 手机操控

- **体感转向**使用 Core Motion 的融合姿态，支持两种横屏方向。校准时锁定界面方向，单侧打满角度、死区、平滑和反向均可调。
- **踏板**可选线性滑动或按住全踩。刹车、油门、快捷键和环视支持多指操作，松手释放。
- **开关和长按**　转向灯、双闪、驻车等点一次开，再点一次关。按钮缩放表示当前按压，灯光颜色跟随游戏遥测，松手后转向灯仍能闪烁。喇叭、车窗和 Enter 等功能支持持续按住。左侧快捷键沿用所选功能的操作方式。
- **视角**支持松手保持、松手平滑回正及双击回正。自动回正优先使用遥测头部角度，没有读数时按滑动量估算。两种模式均需绑定按钮 32。
- **互动和驾驶舱预设**　游戏在前台时，点 Enter 互动。仪表下方一排依次为向左、左前、正前、中间、右前、向右，轻点即可切换。仪表上的滑动与双击仍然可用。
- **显示和隐藏**　在「驾驶设置 → 按键」或「编辑按键布局 → 按键库」分别开关舱内视角栏、左侧快捷键和 Enter。隐藏视角栏会扩大仪表和滑动区。上下两排可单独收起，按键库还保留了六个可单独放置的视角。
- **左侧快捷键**　原视角入口默认改为地图，沿用原位置、大小和显示状态。在「驾驶设置 → 按键 → 左侧功能」点选图标，可换成任意一个 vJoy 功能。地图默认使用按钮 26，需在游戏里绑定。快捷键沿用所选功能的编号，原按键可保持隐藏。
- **布局**　可拖动、缩放、改名、隐藏和更换 vJoy 映射。按键库中的「左侧快捷键」和普通按键都可单独编辑，设置会自动保存。
- **仪表与触感**显示车速、挡位、转向灯及车辆状态。按键、回正、连接、断开、换挡、颠簸、冲击可分别开关、试振和调整强度。后两项根据悬挂及加速度估算。iOS 26 使用系统 Liquid Glass 控件，iOS 17 至 18 使用系统材质。
- **停止控制**可点手机「暂停」或电脑「停止控制」。连续 300 毫秒未收到有效控制时，接收器释放全部按钮和踏板，方向与视角轴回中。断线后需重新校准。请在游戏中停车后再切换应用。

## Windows 外观

接收器使用 WinUI 3。点「个性化」可以跟随 Windows、切换浅色或深色，并为方向盘、连接和驾驶面板选择系统强调色、预设色或自定义颜色。修改时实时预览，保存后下次启动仍然生效。请完整解压新版到独立目录，保留运行库和资源文件。

## 连接与隐私

Wi-Fi 在选中的 IPv4 地址监听 UDP 和 TCP 42730。两端均为 0.2.1 或更高版本时支持自动切换，0.2.0 仍可用 UDP。电脑连接面板的诊断按钮显示收到的请求、配对码校验和回包统计。切换网卡或刷新时会更换随机配对密钥。消息有 HMAC-SHA256 校验，内容未加密。请只在可信网络使用，不要公开二维码或配对码。蓝牙使用系统加密的 GATT 通道，无需接入局域网。相机仅用于在手机上读取配对二维码。程序不需要账号或云端转发。

接收器不会自动改写存档、游戏按键或防火墙。只有在用户选择游戏程序并确认后才会复制遥测插件。有关控制帧、握手、仪表和断线保护见 [通信协议](docs/Protocol.md)。

## 开发和验证

**Windows** 需要 PowerShell 7、.NET 10 SDK、Visual Studio C++ 桌面生成工具及 Windows SDK。在项目根目录执行以下命令。

```powershell
dotnet run -c Release --project windows/Tests
dotnet run -c Release --project windows/Integration
./scripts/plugin.ps1 -Test
./scripts/windows.ps1 -Zip
```

集成测试通过本机回环 UDP、TCP 和独立共享内存验证控制、遥测、超时和急停，使用模拟 vJoy 和键盘验证焦点与按键释放。插件测试直接加载生成的 x64 DLL 并模拟 SCS 回调。打包脚本检查 WinUI 3 启动、回环配对、二维码刷新、透明矢量标志、配色和窗口缩放居中，输出 `artifacts/Wheel-Windows-x64.zip`。

在自己的电脑上可另行运行 `dotnet run -c Release --project windows/Integration -- --check-lan`。这会让备用通道测试在推荐网卡的本地地址上使用临时端口自发自收，不会向其他设备发送数据。此检查无法验证手机到电脑之间的无线链路。

**macOS** 需要 Xcode 26、iOS 26 模拟器、XcodeGen 和 Python 3。在项目根目录执行以下命令。

```bash
swift test --package-path ios
bash scripts/ios.sh
```

脚本检查真机平台、arm64、资源、描述文件和 IPA 完整性，并在 iPhone 模拟器中测试主要界面。可分别用 `bash scripts/ios.sh device` 和 `bash scripts/ios.sh simulator` 运行两步。GitHub 在真机包通过校验后上传 IPA，随后执行界面测试。模拟器的临时签名仅用于测试，真机包仍需自行签名。自动化测试无法验证手持转向的实际手感、蓝牙无线链路、手机振动或真实游戏中的键位响应。

## 依赖

二维码由 [QRCoder](https://github.com/Shane32/QRCoder) 生成。插件构建脚本从 SCS 官网获取并校验 [Telemetry SDK 1.17](https://modding.scssoft.com/wiki/Documentation/Engine/SDK/Telemetry)，许可随 DLL 分发。vJoy 由用户单独安装。项目独立开发，与 Apple、SCS Software 和 SteerWave 无隶属关系。
