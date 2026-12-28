# ETS2 iPhone Wheel

使用 iPhone 体感转向控制 Windows 版《欧洲卡车模拟 2》。本项目独立开发，与 SCS Software、Apple 及 SteerWave 无隶属关系。

项目处于开发阶段。Windows 控制端使用 vJoy，遥测插件使用 [SCS SDK](https://modding.scssoft.com/wiki/Documentation/Engine/SDK/Telemetry) 1.17。iPhone 客户端使用 SwiftUI 和 Core Motion，安装包由使用者自行签名。

## 本地验证

在安装 .NET 10 SDK、Visual Studio C++ 桌面工具和 Windows SDK 的 64 位 Windows 上运行以下命令。

```powershell
dotnet run --project windows/Tests
./scripts/plugin.ps1 -Test
```

测试使用模拟输入，无需启动游戏。构建插件会从 SCS 官网下载并校验 SDK，将 SDK 许可与 DLL 一并放在 `artifacts/plugin`。
