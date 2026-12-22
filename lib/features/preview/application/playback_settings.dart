import 'dart:async';

import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 解码方式。默认硬件解码；失败时由播放会话自动切到软件解码。
enum PlaybackDecodeMode {
  hardware,
  software,
}

class PlaybackPrefs {
  const PlaybackPrefs({
    this.decode = PlaybackDecodeMode.hardware,
  });

  final PlaybackDecodeMode decode;

  PlaybackPrefs copyWith({
    PlaybackDecodeMode? decode,
  }) {
    return PlaybackPrefs(
      decode: decode ?? this.decode,
    );
  }
}

class PlaybackDiagnostics {
  const PlaybackDiagnostics({
    required this.decodeLabel,
    required this.resolutionLabel,
    required this.updatedAt,
  });

  final String decodeLabel;
  final String resolutionLabel;
  final DateTime updatedAt;
}

/// 播放设置。未改动时使用硬件解码。
abstract final class PlaybackSettings {
  static const hardwareFallbackHint = '硬件解码失败，已自动切换为软件解码';

  static const _decodeKey = 'playback.decode';
  static const _diagDecodeKey = 'playback.diag.decode';
  static const _diagResolutionKey = 'playback.diag.resolution';
  static const _diagAtKey = 'playback.diag.at';

  static Future<PlaybackPrefs> load() async {
    final prefs = await SharedPreferences.getInstance();
    return PlaybackPrefs(decode: _decodeOf(prefs.getString(_decodeKey)));
  }

  static Future<void> save(PlaybackPrefs value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_decodeKey, value.decode.name);
  }

  static Future<void> reset() => save(const PlaybackPrefs());

  static Future<PlaybackDiagnostics?> loadDiagnostics() async {
    final prefs = await SharedPreferences.getInstance();
    final decode = prefs.getString(_diagDecodeKey);
    final resolution = prefs.getString(_diagResolutionKey);
    final at = prefs.getInt(_diagAtKey);
    if (decode == null || resolution == null || at == null) {
      return null;
    }
    return PlaybackDiagnostics(
      decodeLabel: decode,
      resolutionLabel: resolution,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(at),
    );
  }

  static VideoControllerConfiguration controllerConfiguration(
    PlaybackPrefs prefs,
  ) {
    final software = prefs.decode == PlaybackDecodeMode.software;
    return VideoControllerConfiguration(
      hwdec: software ? 'no' : null,
      enableHardwareAcceleration: !software,
    );
  }

  static Future<void> captureDiagnostics({
    required Player player,
    required PlaybackPrefs prefs,
  }) async {
    final platform = player.platform;
    var hwdec = '';
    var width = player.state.videoParams.dw ?? player.state.videoParams.w;
    var height = player.state.videoParams.dh ?? player.state.videoParams.h;
    if (platform is NativePlayer) {
      for (var i = 0; i < 8; i++) {
        try {
          hwdec = (await platform.getProperty('hwdec-current')).trim();
        } catch (_) {}
        if (hwdec.isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      try {
        final w = int.tryParse(await platform.getProperty('width'));
        final h = int.tryParse(await platform.getProperty('height'));
        if (w != null && w > 0) width = w;
        if (h != null && h > 0) height = h;
      } catch (_) {}
    }

    final decodeLabel = _decodeLabel(hwdec, prefs.decode);
    final resolutionLabel = (width != null &&
            height != null &&
            width > 0 &&
            height > 0)
        ? '$width×$height'
        : '未知';

    final store = await SharedPreferences.getInstance();
    await store.setString(_diagDecodeKey, decodeLabel);
    await store.setString(_diagResolutionKey, resolutionLabel);
    await store.setInt(_diagAtKey, DateTime.now().millisecondsSinceEpoch);
  }

  static bool isCodecOpenError(String message) {
    final text = message.toLowerCase();
    return text.contains('codec') || text.contains('could not open');
  }

  static bool hasVideoSize(Player player) {
    final params = player.state.videoParams;
    final width = params.dw ?? params.w ?? 0;
    final height = params.dh ?? params.h ?? 0;
    return width > 0 && height > 0;
  }

  static Future<String> readProperty(Player player, String name) async {
    final platform = player.platform;
    if (platform is! NativePlayer) return '';
    try {
      return (await platform.getProperty(name)).trim();
    } catch (_) {
      return '';
    }
  }

  static Future<String> currentHwdec(Player player) async {
    final platform = player.platform;
    if (platform is! NativePlayer) return '';
    var hwdec = '';
    for (var i = 0; i < 12; i++) {
      try {
        hwdec = (await platform.getProperty('hwdec-current')).trim();
      } catch (_) {}
      if (hwdec.isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    return hwdec;
  }

  static String _decodeLabel(String hwdec, PlaybackDecodeMode mode) {
    if (hwdec.isEmpty || hwdec == 'no') {
      return mode == PlaybackDecodeMode.software ? '软件解码' : '软件解码（未用上硬件）';
    }
    return '硬件解码（$hwdec）';
  }

  static PlaybackDecodeMode _decodeOf(String? raw) {
    return switch (raw) {
      'software' => PlaybackDecodeMode.software,
      _ => PlaybackDecodeMode.hardware,
    };
  }
}
