# Windows 安装包 — 怎么用

## 一条命令打完整安装包

在仓库**根目录**打开 PowerShell，执行：

```powershell
.\packaging\windows\build_installer.ps1
```

脚本会自动完成：检查本地 `assets\ffmpeg.exe` → `flutter build windows --release` → 拷贝图标与 MSVC 运行库 → 用 Inno Setup 生成安装包。

完成后安装包在：

```text
packaging\windows\output\HaiLiMaoFiles-Setup-<版本号>.exe
```

版本号取自根目录 `pubspec.yaml` 的 `version`（例如 `2.0.0+1` → `HaiLiMaoFiles-Setup-2.0.0.exe`）。  
应用显示名 / 快捷方式：**海狸猫文件**；安装目录名：**HaiLiMaoFiles**。  
把这个 Setup 发给别人安装即可；安装目录里会带上 `ffmpeg.exe`，无需再下载。

---

## 首次打包前要准备什么

| 需要 | 说明 |
|------|------|
| Flutter | `flutter doctor` 里 Windows 无红叉 |
| Visual Studio 2022 | 勾选「使用 C++ 的桌面开发」 |
| [Inno Setup 6](https://jrsoftware.org/isinfo.php) | 安装后需有 `ISCC.exe` |
| `assets\ffmpeg.exe` | 本仓自编译裁剪版（已放在仓库里；**不会**联网下载） |

没有 Inno Setup 时，上面那条命令会在最后一步失败；可先只出 Release 目录（见下方参数）。

---

## 常用参数（仍是同一条脚本）

```powershell
# Release 已经编过，只重新打 Setup.exe
.\packaging\windows\build_installer.ps1 -SkipFlutterBuild

# 只编译 Release，不打安装包（本机还没装 Inno Setup 时）
.\packaging\windows\build_installer.ps1 -SkipInstaller

# 检查当前 Release 目录是否齐全（含 ffmpeg / CRT 等）
.\packaging\windows\verify_bundle.ps1
```

---

## 脚本会做什么（按顺序）

1. 确认 `assets\ffmpeg.exe` 存在（缺失则直接报错，不下载）
2. `flutter build windows --release`
3. 把绿标 `app_icon.ico` 同步到 Release
4. 部署 `vcruntime140.dll` 等 MSVC 运行库
5. 校验 Release 完整性
6. 调用 Inno Setup 编译 `hailimaofiles.iss`

`ffmpeg.exe` 随主程序进安装目录：缩略图抽帧、HLS 转码直接用安装旁的那份，不依赖系统 PATH。

缺 ffmpeg 或要自己重编时，可用 WSL 脚本：

```bash
bash tool/build_ffmpeg_lgpl_wsl.sh
```

默认输出到 `assets/ffmpeg.exe`。不要用网上 GPL 版覆盖。

许可证：主协议 Apache-2.0；`ffmpeg.exe` / media_kit 为 LGPL，见仓库根目录 `LICENSE`、`NOTICE`、`THIRD_PARTY.md`、`licenses/`。安装包会把这些文件打进 `{app}`。

---

## 说明

- `packaging\windows\output\` 已 gitignore，安装包二进制不要提交。
- 卸载会删安装目录并清开机自启，**不会**删用户共享数据目录。
