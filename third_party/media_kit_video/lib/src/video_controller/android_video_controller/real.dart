/// This file is a part of media_kit (https://github.com/media-kit/media-kit).
///
/// Copyright © 2021 & onwards, Hitesh Kumar Saini <saini123hitesh@gmail.com>.
/// All rights reserved.
/// Use of this source code is governed by MIT license that can be found in the LICENSE file.
import 'dart:io';
import 'dart:async';
import 'dart:collection';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:synchronized/synchronized.dart';

import 'package:media_kit/media_kit.dart';

import 'package:media_kit_video/src/utils/output_surface_size.dart';
import 'package:media_kit_video/src/utils/query_decoders.dart';
import 'package:media_kit_video/src/video_controller/platform_video_controller.dart';

/// {@template android_video_controller}
///
/// AndroidVideoController
/// ----------------------
///
/// The [PlatformVideoController] implementation based on native JNI & C/C++ used on Android.
///
/// {@endtemplate}
class AndroidVideoController extends PlatformVideoController
    with WidgetsBindingObserver {
  /// Whether [AndroidVideoController] is supported on the current platform or not.
  static bool get supported => Platform.isAndroid;

  /// Pointer address to the global object reference of `android.view.Surface` i.e. `(intptr_t)(*android.view.Surface)`.
  final ValueNotifier<int?> wid = ValueNotifier<int?>(null);

  /// [Lock] used to synchronize [onLoadHooks], [onUnloadHooks] & [subscription].
  final lock = Lock();

  NativePlayer get platform => player.platform as NativePlayer;

  Future<void> setProperty(String key, String value) async {
    await platform.setProperty(key, value, waitForInitialization: false);
  }

  Future<void> setProperties(Map<String, String> properties) async {
    for (final entry in properties.entries) {
      await setProperty(entry.key, entry.value);
    }
  }

  /// Listener for updating the --wid property.
  Future<void> widListener() {
    return lock.synchronized(_syncVideoOutput);
  }

  /// [StreamSubscription] for listening to video [Rect].
  StreamSubscription<VideoParams>? videoParamsSubscription;

  String? _boundWid;
  String? _boundSurfaceSize;

  /// {@macro android_video_controller}
  AndroidVideoController._(
    super.player,
    super.configuration,
  ) {
    wid.addListener(widListener);
    WidgetsBinding.instance.addObserver(this);
    videoParamsSubscription = player.stream.videoParams.listen(
      (event) => lock.synchronized(() async {
        final int width;
        final int height;
        if (event.rotate == 0 || event.rotate == 180) {
          width = event.dw ?? 0;
          height = event.dh ?? 0;
        } else {
          // width & height are swapped for 90 or 270 degrees rotation.
          width = event.dh ?? 0;
          height = event.dw ?? 0;
        }

        if (width == 0 || height == 0) {
          return;
        }
        // The GPU surface is already the screen size. Video parameters only
        // mark that a frame can be shown; resizing here recreates MediaCodec.
        if (!waitUntilFirstFrameRenderedCompleter.isCompleted) {
          waitUntilFirstFrameRenderedCompleter.complete();
        }
      }),
    );
  }

  @override
  void didChangeMetrics() {
    unawaited(lock.synchronized(() async {
      await _applyScreenSurfaceSize();
      await _syncVideoOutput();
    }));
  }

  Future<void> _ensureScreenSurfaceBound() async {
    await _applyScreenSurfaceSize();
    await _syncVideoOutput();
  }

  Future<void> _applyScreenSurfaceSize() async {
    var target = screenOutputSize();
    final sizeDeadline = DateTime.now().add(const Duration(seconds: 2));
    while ((target.width <= 1 || target.height <= 1) &&
        DateTime.now().isBefore(sizeDeadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      target = screenOutputSize();
    }
    if (target.width <= 1 || target.height <= 1) return;

    final width = target.width;
    final height = target.height;
    final isSame = width == rect.value?.width.toInt() &&
        height == rect.value?.height.toInt() &&
        (wid.value ?? 0) != 0;
    if (!isSame) {
      final handle = await player.handle;

      await _channel.invokeMethod(
        'VideoOutputManager.SetSurfaceSize',
        {
          'handle': handle.toString(),
          'width': width.toString(),
          'height': height.toString(),
        },
      );

      // Native resize publishes the new rect and wid together. Wait for that
      // callback so vo=gpu binds once, on the final surface.
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (DateTime.now().isBefore(deadline)) {
        final current = rect.value;
        final currentWid = wid.value ?? 0;
        if (currentWid != 0 &&
            current != null &&
            current.width.toInt() == width &&
            current.height.toInt() == height) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  }

  /// Binds mpv to the Android surface after the screen-sized surface exists.
  /// Binding happens before media is opened, so hardware decode starts once.
  Future<void> _syncVideoOutput() async {
    final width = rect.value?.width.toInt() ?? 0;
    final height = rect.value?.height.toInt() ?? 0;
    final widInt = wid.value ?? 0;
    final surfaceReady = widInt != 0 && width > 1 && height > 1;
    final target = screenOutputSize();
    final sizeMatchesScreen = target.width <= 1 ||
        target.height <= 1 ||
        (width == target.width && height == target.height);

    if (!surfaceReady || !sizeMatchesScreen) {
      if (_boundWid != null || widInt == 0) {
        await setProperty('vo', 'null');
        await setProperty('vid', 'no');
        await setProperty('force-window', 'no');
        _boundWid = null;
        _boundSurfaceSize = null;
      }
      return;
    }

    final widValue = widInt.toString();
    final androidSurfaceSizeValue = [width, height].join('x');
    if (_boundWid == widValue && _boundSurfaceSize == androidSurfaceSizeValue) {
      return;
    }

    // It is important to re-initialize --vo after --android-surface-size.
    await setProperty('vo', 'null');
    await setProperties(
      {
        // ORDER IS IMPORTANT.
        'android-surface-size': androidSurfaceSizeValue,
        'wid': widValue,
        'force-window': 'yes',
        'vo': configuration.vo!,
        'vid': 'auto',
      },
    );
    _boundWid = widValue;
    _boundSurfaceSize = androidSurfaceSizeValue;

    // Re-bind the decoder to the new surface without restarting from zero.
    // Skip the seek at the start of playback: seeking while position is still
    // near zero recreates MediaCodec a second time.
    final currentPosition = player.state.position;
    if (currentPosition > const Duration(milliseconds: 250)) {
      await player.seek(currentPosition);
    }
  }

  /// {@macro android_video_controller}
  static Future<PlatformVideoController> create(
    Player player,
    VideoControllerConfiguration configuration,
  ) async {
    Future<String> getDefaultHwdec() async {
      // Enforce software rendering in emulators.
      bool hw = configuration.enableHardwareAcceleration;
      final bool isEmulator = await _channel.invokeMethod('Utils.IsEmulator');
      if (isEmulator) {
        hw = false;
        debugPrint('media_kit: Emulator detected.');
        debugPrint('media_kit: Enforcing S/W rendering.');
      }
      return hw ? 'auto-safe' : 'no';
    }

    // Update [configuration] to have default values.
    configuration = configuration.copyWith(
      vo: configuration.vo ?? 'gpu',
      hwdec: configuration.hwdec ?? await getDefaultHwdec(),
    );

    // Retrieve the native handle of the [Player].
    final handle = await player.handle;
    // Return the existing [VideoController] if it's already created.
    if (_controllers.containsKey(handle)) {
      return _controllers[handle]!;
    }

    // In case no video-decoders are found, this means media_kit_libs_***_audio is being used.
    // Thus, --vid=no is required to prevent libmpv from trying to decode video (otherwise bad things may happen).
    //
    // Search for common H264 decoder to check if video support is available.
    final decoders = await queryDecoders(handle);
    if (!decoders.contains('h264')) {
      throw UnsupportedError(
        '[VideoController] is not available.'
        ' '
        'Please use media_kit_libs_***_video instead of media_kit_libs_***_audio.',
      );
    }

    // Creation:
    final controller = AndroidVideoController._(
      player,
      configuration,
    );

    // Register [_dispose] for execution upon [Player.dispose].
    player.platform?.release.add(controller._dispose);

    // Store the [VideoController] in the [_controllers].
    _controllers[handle] = controller;

    await controller.setProperties(
      {
        // It is necessary to set vo=null here to avoid SIGSEGV, --wid must be assigned before vo=gpu is set.
        // force-window stays off and vid stays disabled until the final surface is attached.
        'vo': 'null',
        'hwdec': configuration.hwdec!,
        'vid': 'no',
        'opengl-es': 'yes',
        'force-window': 'no',
        'gpu-context': 'android',
        'keepaspect': 'yes',
        'sub-use-margins': 'no',
        'sub-font-provider': 'none',
        'sub-scale-with-window': 'yes',
        'hwdec-codecs': 'h264,hevc,mpeg4,mpeg2video,vp8,vp9,av1',
      },
    );

    await _channel.invokeMethod(
      'VideoOutputManager.Create',
      {
        'handle': handle.toString(),
      },
    );

    // Size and bind the screen surface before the caller opens media.
    await controller.lock.synchronized(controller._ensureScreenSurfaceBound);

    // Return the [PlatformVideoController].
    return controller;
  }

  /// Sets the required size of the video output.
  /// This may yield substantial performance improvements if a small [width] & [height] is specified.
  ///
  /// Remember:
  /// * “Premature optimization is the root of all evil”
  /// * “With great power comes great responsibility”
  @override
  Future<void> setSize({
    int? width,
    int? height,
  }) {
    throw UnsupportedError(
      '[AndroidVideoController.setSize] is not available on Android',
    );
  }

  /// Disposes the instance. Releases allocated resources back to the system.
  Future<void> _dispose() async {
    super.dispose();
    wid.dispose();
    wid.removeListener(widListener);
    WidgetsBinding.instance.removeObserver(this);
    await videoParamsSubscription?.cancel();
    final handle = await player.handle;
    _controllers.remove(handle);
    await _channel.invokeMethod(
      'VideoOutputManager.Dispose',
      {
        'handle': handle.toString(),
      },
    );
  }

  /// Currently created [AndroidVideoController]s.
  static final _controllers = HashMap<int, AndroidVideoController>();

  /// [MethodChannel] for invoking platform specific native implementation.
  static final _channel =
      const MethodChannel('com.alexmercerind/media_kit_video')
        ..setMethodCallHandler(
          (MethodCall call) async {
            try {
              debugPrint(call.method.toString());
              debugPrint(call.arguments.toString());
              switch (call.method) {
                case 'VideoOutput.Resize':
                  {
                    // Notify about updated texture ID & [Rect].
                    final int handle = call.arguments['handle'];
                    final Rect rect = Rect.fromLTWH(
                      call.arguments['rect']['left'] * 1.0,
                      call.arguments['rect']['top'] * 1.0,
                      call.arguments['rect']['width'] * 1.0,
                      call.arguments['rect']['height'] * 1.0,
                    );
                    final int id = call.arguments['id'];
                    final int wid = call.arguments['wid'];
                    _controllers[handle]?.rect.value = rect;
                    _controllers[handle]?.id.value = id;
                    _controllers[handle]?.wid.value = wid;
                    break;
                  }
                case 'VideoOutput.WaitUntilFirstFrameRenderedNotify':
                  {
                    // Notify about updated texture ID & [Rect].
                    final int handle = call.arguments['handle'];
                    debugPrint(handle.toString());
                    // Notify about the first frame being rendered.
                    final completer = _controllers[handle]
                        ?.waitUntilFirstFrameRenderedCompleter;
                    if (!(completer?.isCompleted ?? true)) {
                      completer?.complete();
                    }
                    break;
                  }
                default:
                  {
                    break;
                  }
              }
            } catch (exception, stacktrace) {
              debugPrint(exception.toString());
              debugPrint(stacktrace.toString());
            }
          },
        );
}
