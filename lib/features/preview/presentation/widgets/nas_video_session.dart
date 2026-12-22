import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../core/common/app_logger.dart';
import '../../application/nas_video_player_config.dart';
import '../../application/playback_settings.dart';

/// 已配置缓冲定案的 media_kit 会话（画廊 / 兼容预览页共用）。
class NasVideoSession {
  NasVideoSession();

  Player? _player;
  VideoController? _controller;
  PlaybackPrefs _prefs = const PlaybackPrefs();
  String? _localPath;
  String? _remoteUrl;
  Map<String, String>? _remoteHeaders;
  var _playOnOpen = true;
  var _disableTlsVerify = false;
  var _codecOpenFailed = false;
  var _didFallbackToSoftware = false;
  String? _fallbackHint;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<bool>? _bufferingSub;
  double _playbackSpeed = 1.0;
  final ValueNotifier<double> speedNotifier = ValueNotifier(1.0);
  final ValueNotifier<int> fallbackHintListenable = ValueNotifier(0);

  Player? get player => _player;
  VideoController? get controller => _controller;
  bool get isReady => _player != null && _controller != null;
  bool get didFallbackToSoftware => _didFallbackToSoftware;

  void showDecodeFallbackHint(BuildContext context) {
    final text = _fallbackHint;
    if (text == null || text.isEmpty) return;
    _fallbackHint = null;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// 打开本机文件。
  Future<void> openLocal(String path, {bool play = true}) async {
    AppLogger.logVerbose(
      'NasVideoSession.openLocal',
      scope: 'video_diag',
      details: {'path': path, 'play': play},
    );
    _localPath = path;
    _remoteUrl = null;
    _remoteHeaders = null;
    _playOnOpen = play;
    _disableTlsVerify = false;
    _didFallbackToSoftware = false;
    _fallbackHint = null;
    await _openPrepared();
  }

  /// 打开对端 HTTPS 流（Bearer 头由调用方提供）。
  Future<void> openRemote({
    required String url,
    required Map<String, String> headers,
    bool play = true,
  }) async {
    AppLogger.logVerbose(
      'NasVideoSession.openRemote',
      scope: 'video_diag',
      details: {
        'url': url,
        'play': play,
        'headerCount': headers.length,
        'headerKeys': headers.keys.toList(growable: false),
      },
    );
    _localPath = null;
    _remoteUrl = url;
    _remoteHeaders = headers;
    _playOnOpen = play;
    _disableTlsVerify = true;
    _didFallbackToSoftware = false;
    _fallbackHint = null;
    await _openPrepared();
  }

  Future<void> _openPrepared({PlaybackPrefs? overridePrefs}) async {
    final prefs = overridePrefs ?? await PlaybackSettings.load();
    try {
      await _openWithPrefs(overridePrefs: prefs);
      await _fallbackHardwareDecodeIfNeeded();
    } catch (e) {
      if (prefs.decode != PlaybackDecodeMode.hardware) rethrow;
      await _reopenWithSoftwareDecode();
    }
  }

  Future<void> _openWithPrefs({
    PlaybackPrefs? overridePrefs,
    Duration resumePosition = Duration.zero,
    bool? playAfterOpen,
  }) async {
    await _preparePlayer(
      disableTlsVerify: _disableTlsVerify,
      overridePrefs: overridePrefs,
    );
    await _player!.setRate(_playbackSpeed);
    // 打开前等输出表面就绪：Android 等屏幕尺寸表面；Windows 等纹理 ID。
    await _waitForOutputSurface();
    final localPath = _localPath;
    if (localPath != null) {
      await _player!.open(Media(localPath), play: false);
    } else {
      await _player!.open(
        Media(_remoteUrl!, httpHeaders: _remoteHeaders),
        play: false,
      );
    }
    if (resumePosition > Duration.zero) {
      await _player!.seek(resumePosition);
    }
    final shouldPlay = playAfterOpen ?? _playOnOpen;
    if (shouldPlay) {
      await _player!.play();
    }
    await _afterOpen();
  }

  Future<void> _preparePlayer({
    required bool disableTlsVerify,
    PlaybackPrefs? overridePrefs,
  }) async {
    await dispose();
    final prefs = overridePrefs ?? await PlaybackSettings.load();
    _prefs = prefs;
    final player = NasVideoPlayerConfig.createPlayer();
    await NasVideoPlayerConfig.applyMpvProperties(
      player,
      disableTlsVerify: disableTlsVerify,
    );
    _attachDiagStreams(player);
    _player = player;
    _controller = VideoController(
      player,
      configuration: PlaybackSettings.controllerConfiguration(prefs),
    );
    await _controller!.platform.future;
    AppLogger.logVerbose(
      'NasVideoSession.player ready',
      scope: 'video_diag',
      details: {
        'disableTlsVerify': disableTlsVerify,
        'decode': prefs.decode.name,
      },
    );
  }

  void _attachDiagStreams(Player player) {
    _codecOpenFailed = false;
    _errorSub = player.stream.error.listen((msg) {
      if (msg.isEmpty) return;
      if (PlaybackSettings.isCodecOpenError(msg)) {
        _codecOpenFailed = true;
      }
      AppLogger.log(
        'media_kit error',
        scope: 'video_diag',
        details: {'error': msg},
      );
    });
    _playingSub = player.stream.playing.listen((playing) {
      AppLogger.logVerbose(
        'media_kit playing',
        scope: 'video_diag',
        details: {'playing': playing},
      );
    });
    _bufferingSub = player.stream.buffering.listen((buffering) {
      AppLogger.logVerbose(
        'media_kit buffering',
        scope: 'video_diag',
        details: {'buffering': buffering},
      );
    });
  }

  Future<void> _cancelDiagStreams() async {
    await _errorSub?.cancel();
    await _playingSub?.cancel();
    await _bufferingSub?.cancel();
    _errorSub = null;
    _playingSub = null;
    _bufferingSub = null;
  }

  Future<void> _waitForOutputSurface() async {
    final player = _player;
    final controller = _controller;
    if (player == null || controller == null) return;
    if (Platform.isWindows) {
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (DateTime.now().isBefore(deadline)) {
        if (controller.id.value != null) return;
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
      return;
    }
    if (!Platform.isAndroid) return;
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (DateTime.now().isBefore(deadline)) {
      final rect = controller.rect.value;
      if (controller.id.value != null &&
          rect != null &&
          rect.width > 1 &&
          rect.height > 1) {
        final vo = await PlaybackSettings.readProperty(player, 'vo');
        final currentVo =
            await PlaybackSettings.readProperty(player, 'current-vo');
        final bound = (vo.isNotEmpty && vo != 'null') ||
            (currentVo.isNotEmpty && currentVo != 'null');
        if (bound) return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  Future<void> _afterOpen() async {
    final player = _player;
    final controller = _controller;
    if (player == null || controller == null) return;
    try {
      await PlaybackSettings.captureDiagnostics(
        player: player,
        prefs: _prefs,
      );
    } catch (e) {
      await dispose();
      rethrow;
    }
  }

  Future<void> _fallbackHardwareDecodeIfNeeded() async {
    if (_prefs.decode != PlaybackDecodeMode.hardware) return;
    final player = _player;
    if (player == null) return;
    final hwdec = await PlaybackSettings.currentHwdec(player);
    final hardwareReady = hwdec.isNotEmpty && hwdec != 'no';
    if (!_codecOpenFailed && hardwareReady) return;
    if (!_codecOpenFailed &&
        hwdec.isEmpty &&
        PlaybackSettings.hasVideoSize(player)) {
      return;
    }
    final playable =
        !_codecOpenFailed && PlaybackSettings.hasVideoSize(player);
    AppLogger.logVerbose(
      'NasVideoSession.hardware decode fallback',
      scope: 'video_diag',
      details: {
        'codecOpenFailed': _codecOpenFailed,
        'hwdec': hwdec,
        'hardwareReady': hardwareReady,
        'playable': playable,
      },
    );
    if (playable) {
      _didFallbackToSoftware = true;
      _emitFallbackHint(PlaybackSettings.hardwareFallbackHint);
      await PlaybackSettings.captureDiagnostics(
        player: player,
        prefs: const PlaybackPrefs(decode: PlaybackDecodeMode.software),
      );
      return;
    }
    await _reopenWithSoftwareDecode();
  }

  Future<void> _reopenWithSoftwareDecode() async {
    final position = _player?.state.position ?? Duration.zero;
    final playing = _player?.state.playing ?? _playOnOpen;
    _didFallbackToSoftware = true;
    _emitFallbackHint(PlaybackSettings.hardwareFallbackHint);
    await _openWithPrefs(
      overridePrefs: const PlaybackPrefs(decode: PlaybackDecodeMode.software),
      resumePosition: position,
      playAfterOpen: playing || _playOnOpen,
    );
  }

  void _emitFallbackHint(String text) {
    _fallbackHint = text;
    fallbackHintListenable.value++;
  }

  Future<void> play() async => _player?.play();

  Future<void> pause() async => _player?.pause();

  Future<void> setPlaybackSpeed(double speed) async {
    final player = _player;
    if (player == null) {
      _playbackSpeed = speed;
      speedNotifier.value = speed;
      return;
    }
    await player.setRate(speed);
    _playbackSpeed = speed;
    speedNotifier.value = speed;
  }

  /// 倍速按钮（ValueNotifier 绕过 MaterialVideoControlsTheme 不刷新）。
  Widget buildSpeedButton() {
    return ValueListenableBuilder<double>(
      valueListenable: speedNotifier,
      builder: (context, speed, _) {
        return PopupMenuButton<double>(
          tooltip: '播放倍速',
          onSelected: (s) => unawaited(setPlaybackSpeed(s)),
          itemBuilder: (context) => [
            for (final s in NasVideoPlayerConfig.speedOptions)
              PopupMenuItem<double>(
                value: s,
                child: Row(
                  children: [
                    if (s == speed)
                      const Icon(Icons.check, size: 18)
                    else
                      const SizedBox(width: 18),
                    const SizedBox(width: 8),
                    Text('${NasVideoPlayerConfig.formatSpeed(s)}x'),
                  ],
                ),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '${NasVideoPlayerConfig.formatSpeed(speed)}x',
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
        );
      },
    );
  }

  MaterialVideoControlsThemeData buildControlsTheme({
    List<Widget> trailing = const [],
  }) {
    return MaterialVideoControlsThemeData(
      seekOnDoubleTap: true,
      seekOnDoubleTapForwardDuration: const Duration(seconds: 5),
      seekOnDoubleTapBackwardDuration: const Duration(seconds: 5),
      speedUpOnLongPress: true,
      speedUpFactor: 2.0,
      controlsHoverDuration: const Duration(seconds: 5),
      bottomButtonBar: [
        const MaterialPlayOrPauseButton(),
        const MaterialPositionIndicator(),
        const Spacer(),
        buildSpeedButton(),
        ...trailing,
      ],
      seekBarMargin: const EdgeInsets.only(left: 16, right: 16, bottom: 48),
      bottomButtonBarMargin: const EdgeInsets.only(
        left: 16,
        right: 8,
        bottom: 4,
      ),
      buttonBarHeight: 40,
    );
  }

  Future<void> dispose() async {
    await _cancelDiagStreams();
    final player = _player;
    _player = null;
    _controller = null;
    if (player != null) {
      try {
        await player.dispose();
      } catch (_) {}
    }
  }

  void disposeNotifiers() {
    speedNotifier.dispose();
    fallbackHintListenable.dispose();
  }
}
