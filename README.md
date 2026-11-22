# diubangwenjian

局域网 P2P 互传 / NAS 浏览（Flutter，当前以 Windows 桌面为主）。

## 架构注意事项

开发涉及对端连接、设备列表导航、WS 状态时，请先读：

- [docs/architecture_notes.md](docs/architecture_notes.md) — **对端 WS 显式 leave**、易遗漏断连的检查清单
- [docs/聊天互传路线综合策略.md](docs/聊天互传路线综合策略.md) — 聊天/NAS 落地、收包对称、预览缓存
- [docs/peer_device_model_and_status_plan.md](docs/peer_device_model_and_status_plan.md) — 伙伴模型与 `peer.status`

## Windows 构建流程

两个脚本职责不同，不要混用：

| 脚本 | 做什么 | 会不会产出安装包 |
|------|--------|------------------|
| `.\tool_winbootstrap\bootstrap_windows.ps1` | 准备/校验构建依赖（media_kit 可下载；**ffmpeg 只用本地**） | **不会** |
| `.\packaging\windows\build_installer.ps1` | `flutter build windows --release` + Inno Setup 打安装包 | **会** |

### 1. 环境准备（首次）

- Flutter（`flutter doctor` 里 Windows 无红叉）
- Visual Studio 2022，勾选「使用 C++ 的桌面开发」
- [Inno Setup 6](https://jrsoftware.org/isinfo.php)（要有 `ISCC.exe`；没有也能先编 Release，见下方参数）
- 本仓裁剪版 `assets\ffmpeg.exe`（**强制本地，构建不会联网下载 FFmpeg**）

缺 ffmpeg 时在 WSL 重编：

```bash
bash tool/build_ffmpeg_lgpl_wsl.sh
```

默认写入 `assets/ffmpeg.exe`。不要用网上 GPL / BtbN 大包覆盖。

### 2. （可选）只准备依赖

在仓库**根目录** PowerShell：

```powershell
# 全部依赖：media_kit + 校验本地 ffmpeg
.\tool_winbootstrap\bootstrap_windows.ps1

# 只要 media_kit（安装包脚本内部也会这样调）
.\tool_winbootstrap\bootstrap_windows.ps1 -Only media_kit

# 只校验本地 ffmpeg（不下载）
.\tool_winbootstrap\bootstrap_windows.ps1 -Only ffmpeg
```

跑完到此为止：依赖就绪，**没有** Setup.exe。

### 3. 打安装包（正式构建）

```powershell
.\packaging\windows\build_installer.ps1
```

顺序大致是：

1. 确认 `assets\ffmpeg.exe` 存在  
2. 如有 bootstrap，仅 `-Only media_kit`（不碰 ffmpeg 下载）  
3. `flutter build windows --release`  
4. 同步图标、拷贝 MSVC 运行库、校验 Release  
5. 用 Inno Setup 编译 `packaging\windows\diubangwenjian.iss`

产物：

```text
packaging\windows\output\DiuBangWenJian-Beta-Setup-<版本号>.exe
```

版本号来自根目录 `pubspec.yaml` 的 `version`（例如 `0.1.0+1` → `DiuBangWenJian-Beta-Setup-0.1.0.exe`）。

常用参数：

```powershell
# 已有 Release，只重打 Setup
.\packaging\windows\build_installer.ps1 -SkipFlutterBuild

# 只编 Release，不打安装包（还没装 Inno Setup 时）
.\packaging\windows\build_installer.ps1 -SkipInstaller

# 检查 Release 是否齐全（含 ffmpeg / CRT 等）
.\packaging\windows\verify_bundle.ps1
```

更细的说明见 [packaging/windows/README.md](packaging/windows/README.md)。

### 4. 日常开发（不打包）

```powershell
flutter pub get
flutter run -d windows
# 或
flutter build windows --debug
```

Release 目录（不经 Inno）：`build\windows\x64\runner\Release\`，其中 `ffmpeg.exe` 由 CMake 从 `assets\ffmpeg.exe` 拷到 exe 旁。
