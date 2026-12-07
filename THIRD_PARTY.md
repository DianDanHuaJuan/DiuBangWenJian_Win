# 第三方组件与许可证（Windows）

本项目源代码采用 **Apache License 2.0**（见根目录 `LICENSE`、`licenses/Apache-2.0.txt`、`NOTICE`）。

下列组件的许可证**独立于**本项目主协议，分发安装包或 `ffmpeg.exe` 时须一并遵守其义务。

## LGPL 组件（须附带许可证与对应源码说明）

完整许可证文本：[`licenses/LGPL-2.1.txt`](licenses/LGPL-2.1.txt)

| 组件 | 用途 | 许可证 | 本仓位置 / 上游 |
|------|------|--------|-----------------|
| **FFmpeg**（`ffmpeg.exe`） | 缩略图抽帧、HLS 转码等 | LGPL（本仓裁剪构建，无 GPL 编码器如 libx264） | [`assets/ffmpeg.exe`](assets/ffmpeg.exe)；构建：[`tool/build_ffmpeg_lgpl_wsl.sh`](tool/build_ffmpeg_lgpl_wsl.sh)；上游 <https://ffmpeg.org/> |
| **libmpv** / **FFmpeg** 库（经 media_kit） | 视频预览播放 | LGPL-2.1+（以上游与预编译库声明为准） | pub.dev `media_kit*`；上游 [media_kit](https://github.com/media-kit/media-kit) / [mpv](https://github.com/mpv-player/mpv) |

### LGPL 合规要点（分发二进制时）

1. **保留许可证文本**：安装包或发布目录中保留 `licenses/LGPL-2.1.txt`（或等价副本），并在本文件 / `NOTICE` 中指明 LGPL 组件。建议将 `LICENSE`、`NOTICE`、`THIRD_PARTY.md`、`licenses/` 一并打进安装目录或随安装包提供。
2. **对应源码（Corresponding Source）**：
   - **`ffmpeg.exe`**：由 `tool/build_ffmpeg_lgpl_wsl.sh` 自官方 FFmpeg 源码交叉编译（脚本默认源码路径 `/mnt/d/ffmpeg`）。接收方可按该脚本复现，或向维护者索取该次构建所用源码版本/快照说明。**请勿用网上 GPL 版覆盖 `assets/ffmpeg.exe`。**
   - **libmpv / media_kit 原生库**：使用上游公开发布的源码与构建说明；需要时按上游版本标签获取对应源码。
3. **动态链接 / 可替换**：`ffmpeg.exe` 为独立可执行文件；media_kit 以插件/动态库方式加载。本项目 Apache-2.0 代码未因此 relicensed 为 LGPL。
4. **勿混入 GPL 编码器**：自建脚本明确禁用 GPL-only 组件；更换预编译包前须确认仍为 LGPL。

## 其他第三方

| 组件 | 许可证 | 说明 |
|------|--------|------|
| Flutter / Dart 生态其它依赖 | 各包自有许可证 | 构建产物汇总见 Flutter `NOTICES` / `NOTICES.Z` |

商标、字号与图标不受 Apache-2.0 授予，见 `NOTICE`。
