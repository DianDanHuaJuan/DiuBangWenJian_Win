import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_paths.dart';

/// 在系统文件管理器 / 资源管理器中打开 [absolutePath] 目录。
Future<bool> openStorageFolder(String absolutePath) async {
  final path = absolutePath.trim();
  if (path.isEmpty) return false;
  final dir = Directory(AppPaths.native(path));
  if (!await dir.exists()) return false;

  if (!kIsWeb && Platform.isWindows) {
    final winPath = dir.path.replaceAll('/', '\\');
    await Process.start('explorer', [winPath]);
    return true;
  }

  return false;
}
