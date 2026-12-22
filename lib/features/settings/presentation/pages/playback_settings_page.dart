import 'dart:async';

import 'package:flutter/material.dart';

import '../../../common/widgets/section_header.dart';
import '../../../preview/application/playback_settings.dart';

/// 播放设置：默认硬件解码；硬解失败时自动切软件解码。
class PlaybackSettingsPage extends StatefulWidget {
  const PlaybackSettingsPage({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<PlaybackSettingsPage> createState() => _PlaybackSettingsPageState();
}

class _PlaybackSettingsPageState extends State<PlaybackSettingsPage> {
  PlaybackPrefs _prefs = const PlaybackPrefs();
  var _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    final prefs = await PlaybackSettings.load();
    if (!mounted) return;
    setState(() {
      _prefs = prefs;
      _loading = false;
    });
  }

  Future<void> _save(PlaybackPrefs next) async {
    setState(() => _prefs = next);
    await PlaybackSettings.save(next);
  }

  @override
  Widget build(BuildContext context) {
    final body = _loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(
            padding: EdgeInsets.fromLTRB(
              widget.embedded ? 28 : 20,
              widget.embedded ? 24 : 16,
              widget.embedded ? 28 : 20,
              32,
            ),
            children: [
              if (widget.embedded) ...[
                const SectionHeader(title: '播放设置'),
                const SizedBox(height: 18),
              ],
              const Text(
                '解码方式',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A1918),
                ),
              ),
              const SizedBox(height: 10),
              _DecodeChoiceButton(
                title: '硬件解码',
                subtitle: '使用硬件GPU解码，默认方式',
                selected: _prefs.decode == PlaybackDecodeMode.hardware,
                onTap: () => unawaited(
                  _save(
                    _prefs.copyWith(decode: PlaybackDecodeMode.hardware),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _DecodeChoiceButton(
                title: '软件解码',
                subtitle: '使用CPU软件解码，兼容性更好',
                selected: _prefs.decode == PlaybackDecodeMode.software,
                onTap: () => unawaited(
                  _save(
                    _prefs.copyWith(decode: PlaybackDecodeMode.software),
                  ),
                ),
              ),
            ],
          );

    if (widget.embedded) {
      return ColoredBox(color: const Color(0xFFFCFBF9), child: body);
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF5F4F1),
      appBar: AppBar(
        title: const Text('播放设置'),
        backgroundColor: const Color(0xFFF5F4F1),
      ),
      body: body,
    );
  }
}

class _DecodeChoiceButton extends StatelessWidget {
  const _DecodeChoiceButton({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFEAF3EC) : Colors.white,
      elevation: 2,
      shadowColor: Colors.black.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        mouseCursor: SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minHeight: 76),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? const Color(0xFF3D8A5A)
                  : const Color(0xFFE7E3DA),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: selected
                            ? const Color(0xFF2F6B45)
                            : const Color(0xFF1A1918),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        height: 1.3,
                        color: Color(0xFF8B867C),
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                const Icon(Icons.check, color: Color(0xFF3D8A5A), size: 22),
            ],
          ),
        ),
      ),
    );
  }
}
