import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../app/di/service_locator.dart';
import '../../../../core/file_provider/file_entry.dart';
import '../../../../core/protocol/nas_api_paths.dart';
import '../../../../core/storage/external_volume_browser.dart';
import '../../../../core/storage/media_library_service.dart';
import '../widgets/nas_audio_session.dart';

/// 单曲音频预览页：点开即播，退出即停。
class AudioPreviewPage extends StatefulWidget {
  const AudioPreviewPage({
    super.key,
    required this.entry,
    required this.isSelf,
    this.peerFingerprint,
  });

  final FileEntry entry;
  final bool isSelf;
  final String? peerFingerprint;

  @override
  State<AudioPreviewPage> createState() => _AudioPreviewPageState();
}

class _AudioPreviewPageState extends State<AudioPreviewPage> {
  final NasAudioSession _audio = NasAudioSession();

  var _loading = true;
  String? _error;
  var _playing = false;
  var _buffering = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  final List<StreamSubscription<dynamic>> _subs = [];

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      if (widget.isSelf) {
        final path = await _resolveLocalPath();
        if (path == null || path.isEmpty) {
          throw Exception('本地音频不可用');
        }
        await _audio.openLocal(path, play: true);
      } else {
        final fp = widget.peerFingerprint;
        if (fp == null || fp.isEmpty) {
          throw Exception('缺少对端');
        }
        final target =
            await serviceLocator.peerApiClient().authenticatedGetTarget(
                  fp,
                  NasApiPaths.filesContent,
                  query: {
                    'rootId': widget.entry.rootId,
                    'path': widget.entry.relativePath,
                  },
                );
        if (target == null) {
          throw Exception('无法解析播放地址');
        }
        await _audio.openRemote(
          url: target.url,
          headers: target.headers,
          play: true,
        );
      }

      if (!mounted) {
        await _audio.dispose();
        return;
      }

      _attachStreams();
      setState(() {
        _loading = false;
        _playing = _audio.player?.state.playing ?? true;
        _duration = _audio.player?.state.duration ?? Duration.zero;
        _position = _audio.player?.state.position ?? Duration.zero;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<String?> _resolveLocalPath() async {
    var path = widget.entry.absolutePath;
    if (path != null && path.isNotEmpty && await File(path).exists()) {
      return path;
    }
    if (widget.entry.rootId == MediaLibraryService.rootId) {
      final asset = await serviceLocator
          .mediaLibraryService()
          .findByRelativePath(widget.entry.relativePath);
      if (asset != null) {
        final dir = await getTemporaryDirectory();
        final file = await serviceLocator
            .mediaLibraryService()
            .materializeTemp(asset, dir);
        return file?.path;
      }
    }
    if (widget.entry.rootId
        .startsWith(ExternalVolumeBrowser.rootIdPrefix)) {
      return widget.entry.absolutePath;
    }
    return path;
  }

  void _attachStreams() {
    final player = _audio.player;
    if (player == null) return;
    _subs.addAll([
      player.stream.playing.listen((v) {
        if (mounted) setState(() => _playing = v);
      }),
      player.stream.buffering.listen((v) {
        if (mounted) setState(() => _buffering = v);
      }),
      player.stream.position.listen((v) {
        if (mounted) setState(() => _position = v);
      }),
      player.stream.duration.listen((v) {
        if (mounted) setState(() => _duration = v);
      }),
      player.stream.error.listen((msg) {
        if (msg.isEmpty || !mounted) return;
        setState(() => _error = msg);
      }),
    ]);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    unawaited(_audio.dispose());
    super.dispose();
  }

  Future<void> _togglePlay() async {
    await _audio.playOrPause();
  }

  Future<void> _seek(double value) async {
    final total = _duration.inMilliseconds;
    if (total <= 0) return;
    final ms = (value.clamp(0.0, 1.0) * total).round();
    await _audio.seek(Duration(milliseconds: ms));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: const Color(0xFF1A1918),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          widget.entry.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: Color(0xFF3D8A5A)),
                )
              : _error != null
                  ? Center(
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    )
                  : Column(
                      children: [
                        const Spacer(),
                        Container(
                          width: 160,
                          height: 160,
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.audiotrack_rounded,
                            size: 72,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 28),
                        Text(
                          widget.entry.name,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (_buffering) ...[
                          const SizedBox(height: 12),
                          const Text(
                            '缓冲中…',
                            style: TextStyle(color: Colors.white54, fontSize: 13),
                          ),
                        ],
                        const Spacer(),
                        _buildSeekBar(scheme.primary),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _formatDuration(_position),
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              _formatDuration(_duration),
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        IconButton(
                          onPressed: () => unawaited(_togglePlay()),
                          iconSize: 64,
                          color: Colors.white,
                          icon: Icon(
                            _playing
                                ? Icons.pause_circle_filled
                                : Icons.play_circle_filled,
                          ),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }

  Widget _buildSeekBar(Color primary) {
    final total = _duration.inMilliseconds;
    final value = total <= 0
        ? 0.0
        : (_position.inMilliseconds / total).clamp(0.0, 1.0);
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        activeTrackColor: primary,
        inactiveTrackColor: Colors.white24,
        thumbColor: primary,
      ),
      child: Slider(
        value: value,
        onChanged: total <= 0 ? null : (v) => unawaited(_seek(v)),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final total = d.inSeconds;
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
