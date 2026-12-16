import 'dart:async';

import 'package:media_kit/media_kit.dart';

import '../../../../core/common/app_logger.dart';
import '../../application/nas_video_player_config.dart';

/// 纯音频 media_kit 会话：复用视频侧 TLS/缓冲定案，不创建 VideoController。
class NasAudioSession {
  NasAudioSession();

  Player? _player;
  StreamSubscription<String>? _errorSub;

  Player? get player => _player;
  bool get isReady => _player != null;

  /// 打开本机文件。
  Future<void> openLocal(String path, {bool play = true}) async {
    AppLogger.log(
      'NasAudioSession.openLocal',
      scope: 'audio',
      details: {'path': path, 'play': play},
    );
    await _preparePlayer(disableTlsVerify: false);
    await _player!.open(Media(path), play: play);
    await _disableVideoTrack();
  }

  /// 打开对端 HTTPS 流（Bearer 头由调用方提供）。
  Future<void> openRemote({
    required String url,
    required Map<String, String> headers,
    bool play = true,
  }) async {
    AppLogger.log(
      'NasAudioSession.openRemote',
      scope: 'audio',
      details: {
        'url': url,
        'play': play,
        'headerCount': headers.length,
      },
    );
    await _preparePlayer(disableTlsVerify: true);
    await _player!.open(
      Media(url, httpHeaders: headers),
      play: play,
    );
    await _disableVideoTrack();
  }

  Future<void> _preparePlayer({required bool disableTlsVerify}) async {
    await dispose();
    final player = NasVideoPlayerConfig.createPlayer();
    await NasVideoPlayerConfig.applyMpvProperties(
      player,
      disableTlsVerify: disableTlsVerify,
    );
    _errorSub = player.stream.error.listen((msg) {
      if (msg.isEmpty) return;
      AppLogger.log(
        'media_kit audio error',
        scope: 'audio',
        details: {'error': msg},
      );
    });
    _player = player;
  }

  Future<void> _disableVideoTrack() async {
    final player = _player;
    if (player == null) return;
    try {
      await player.setVideoTrack(VideoTrack.no());
    } catch (_) {}
  }

  Future<void> play() async => _player?.play();

  Future<void> pause() async => _player?.pause();

  Future<void> playOrPause() async => _player?.playOrPause();

  Future<void> seek(Duration position) async => _player?.seek(position);

  Future<void> dispose() async {
    await _errorSub?.cancel();
    _errorSub = null;
    final player = _player;
    _player = null;
    if (player != null) {
      try {
        await player.dispose();
      } catch (_) {}
    }
  }
}
