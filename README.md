# 海狸猫文件（Windows）

局域网 P2P 对等文件互传与 NAS（Flutter / Windows）。

| 项 | 值 |
|----|-----|
| 产品名 | 海狸猫文件 |
| Android applicationId（对照） | `com.hailimaofiles` |
| 版本 | 见 `pubspec.yaml`（2.0.0） |
| 默认共享目录 | 与 Android 对齐：`HaiLiMaoFiles` |

品牌字典与 **密钥待办**：[docs/品牌与包名字典.md](docs/品牌与包名字典.md)。

## 许可证

- 本项目源代码：**Apache License 2.0**（[`LICENSE`](LICENSE)、[`licenses/Apache-2.0.txt`](licenses/Apache-2.0.txt)、[`NOTICE`](NOTICE)）
- **商标**：Apache-2.0 不授予「海狸猫文件」等商标权，详见 `NOTICE`
- **LGPL**：自带 [`assets/ffmpeg.exe`](assets/ffmpeg.exe) 与 media_kit/libmpv — 见 [`THIRD_PARTY.md`](THIRD_PARTY.md)、[`licenses/LGPL-2.1.txt`](licenses/LGPL-2.1.txt)；复现构建用 [`tool/build_ffmpeg_lgpl_wsl.sh`](tool/build_ffmpeg_lgpl_wsl.sh)

## Windows 构建

见 `packaging/windows/README.md` 与 `build_installer.ps1`。产物示例：`HaiLiMaoFiles-Setup-2.0.0.exe`。
