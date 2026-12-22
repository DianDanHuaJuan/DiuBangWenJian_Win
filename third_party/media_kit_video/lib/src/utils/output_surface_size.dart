import 'dart:ui';

class VideoOutputSize {
  const VideoOutputSize(this.width, this.height);

  final int width;
  final int height;
}

/// Caps the Flutter texture / Android surface to the physical screen.
/// Decode resolution stays with the video; only the output surface shrinks.
VideoOutputSize capVideoOutputSize(int width, int height) {
  if (width <= 0 || height <= 0) {
    return VideoOutputSize(width, height);
  }
  final views = PlatformDispatcher.instance.views;
  if (views.isEmpty) {
    return VideoOutputSize(width, height);
  }
  final screen = views.first.physicalSize;
  final screenW = screen.width;
  final screenH = screen.height;
  if (screenW <= 0 || screenH <= 0) {
    return VideoOutputSize(width, height);
  }

  var scale = 1.0;
  if (width > screenW || height > screenH) {
    final scaleX = screenW / width;
    final scaleY = screenH / height;
    scale = scaleX < scaleY ? scaleX : scaleY;
  }

  var outW = (width * scale).round();
  var outH = (height * scale).round();
  if (outW < 1) outW = 1;
  if (outH < 1) outH = 1;
  if (outW > 2 && outW.isOdd) outW -= 1;
  if (outH > 2 && outH.isOdd) outH -= 1;
  return VideoOutputSize(outW, outH);
}

/// Physical screen size used as the Android GPU output surface.
/// Decode resolution stays with the video; mpv scales onto this surface.
VideoOutputSize screenOutputSize() {
  final views = PlatformDispatcher.instance.views;
  if (views.isEmpty) {
    return const VideoOutputSize(0, 0);
  }
  final screen = views.first.physicalSize;
  var width = screen.width.round();
  var height = screen.height.round();
  if (width > 2 && width.isOdd) width -= 1;
  if (height > 2 && height.isOdd) height -= 1;
  if (width < 0) width = 0;
  if (height < 0) height = 0;
  return VideoOutputSize(width, height);
}
