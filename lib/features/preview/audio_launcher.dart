import 'package:flutter/material.dart';

import '../../core/file_provider/file_entry.dart';
import 'presentation/pages/audio_preview_page.dart';

/// Preview 模块音频打开入口（与 [openGalleryPreview] 并列）。
///
/// `features/devices` 等只应 import 本文件，勿直接依赖 [AudioPreviewPage]。
Future<void> openAudioPreview({
  required BuildContext context,
  required FileEntry entry,
  required bool isSelf,
  String? peerFingerprint,
}) async {
  if (!entry.isAudio) return;
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder(
      opaque: true,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (context, animation, secondaryAnimation) => AudioPreviewPage(
        entry: entry,
        isSelf: isSelf,
        peerFingerprint: peerFingerprint,
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        );
      },
    ),
  );
}
