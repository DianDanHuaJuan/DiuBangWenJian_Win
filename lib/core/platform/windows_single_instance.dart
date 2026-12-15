import 'dart:io' show Platform, exit;

import 'package:flutter_alone/flutter_alone.dart';

/// Windows 原生窗口标题（与 `windows/runner/main.cpp` / MaterialApp title 一致）。
const String kWindowsWindowTitle = '海狸猫文件';

/// 确保 Windows 上只跑一个实例。
///
/// 返回 `true` 表示本进程可继续启动；`false` 表示已有实例在跑
///（此时插件会弹窗提示并尝试聚焦已有窗口）。非 Windows 平台恒为 `true`。
Future<bool> ensureWindowsSingleInstance() async {
  if (!Platform.isWindows) return true;

  final config = FlutterAloneConfig.forWindows(
    windowsConfig: const DefaultWindowsMutexConfig(
      packageId: 'com.hailimaofiles',
      appName: 'HaiLiMaoFiles',
    ),
    windowConfig: const WindowConfig(windowTitle: kWindowsWindowTitle),
    messageConfig: const CustomMessageConfig(
      customTitle: '海狸猫文件',
      customMessage: '应用已经在运行，请勿重复打开。',
    ),
  );

  return FlutterAlone.instance.checkAndRun(config: config);
}

/// 释放单实例互斥；仅 Windows 需要。应在应用退出时调用。
Future<void> releaseWindowsSingleInstance() async {
  if (!Platform.isWindows) return;
  await FlutterAlone.instance.dispose();
}

/// 若已有实例在跑则弹窗后退出进程。
Future<void> exitIfWindowsInstanceAlreadyRunning() async {
  if (!await ensureWindowsSingleInstance()) {
    exit(0);
  }
}
