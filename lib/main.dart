import 'package:flutter/material.dart';

import 'app/app.dart';
import 'app/bootstrap.dart';
import 'core/platform/windows_single_instance.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // 再双击启动时弹窗提示并阻止第二实例（须在 bootstrap 前完成）。
  await exitIfWindowsInstanceAlreadyRunning();

  await bootstrap(startupArgs: args);
  // 网格缩略图主存 GridThumbnailCache；全局 ImageCache 略放宽避免滑回反复 decode。
  PaintingBinding.instance.imageCache.maximumSize = 250;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 120 << 20;
  runApp(const HailimaoApp());
  scheduleDeferredStartup();
}
