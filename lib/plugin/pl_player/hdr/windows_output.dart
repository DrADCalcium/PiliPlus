import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:flutter/rendering.dart' show RendererBinding, MatrixUtils;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

const _channel = MethodChannel('piliplus/windows_hdr');

// WindowsOutput already owns a native window. Query its channel directly so
// display changes and initial checks use the same source of HDR information.
Future<Map<String, dynamic>> queryDisplay() async {
  try {
    return await _channel.invokeMapMethod<String, dynamic>('display') ?? {};
  } on PlatformException {
    return {};
  } on MissingPluginException {
    return {};
  }
}

/// Supplies the existing subtitle widget with its Player without allocating
/// a Flutter texture. The HWND is already available before opening the media.
class WindowsOutput extends PlatformVideoController {
  WindowsOutput(Player player, this.hwnd)
    : super(player, const VideoControllerConfiguration());

  final int hwnd;
  Timer? _displayTimer;
  Timer? _mappingTimer;
  bool _reshapingVerified = false;
  DolbyPlayback? _mode;
  DolbyPlayback? get mode => _mode;
  Map<String, dynamic> display = const {};
  bool _recovering = false;
  int _displayEpoch = 0;
  bool _forcedSdr = false;

  bool _safeTarget() => switch (target) {
    'HDR' => display['hdrActive'] == true,
    'SDR' => true,
    _ => false,
  };

  // If the driver leaves a PQ swapchain on an SDR or unconfirmed monitor,
  // let gpu-next render to its default sRGB target. Re-enable negotiation on
  // returning to HDR, without reopening either media stream.
  void _setForceSdr(bool force) {
    if (_closed || _forcedSdr == force) return;
    player.setProperty('target-colorspace-hint', force ? 'no' : 'yes');
    _forcedSdr = force;
  }

  String? get target {
    final gamma = player.getProperty('video-target-params/gamma');
    final primaries = player.getProperty('video-target-params/primaries');
    return switch ((gamma, primaries)) {
      ('pq', 'bt.2020') => 'HDR',
      ('gamma2.2' || 'srgb' || 'bt.1886' || 'gamma2.4', 'bt.709') => 'SDR',
      _ => null,
    };
  }

  // The gpu-next window capture includes its color conversion. Keep the
  // output in an isolated temporary directory until Flutter decodes it.
  Future<ui.Image?> capture() async {
    if (_closed || !ready.value) return null;
    final dir = await Directory.systemTemp.createTemp('piliplus-frame-');
    try {
      if (_closed) return null;
      final file = File('${dir.path}/frame.png');
      await player.command(['screenshot-to-file', file.path, 'window']);
      if (_closed || !ready.value) return null;
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } finally {
      await dir.delete(recursive: true);
    }
  }

  bool get reshapingVerified => _reshapingVerified;
  bool _closed = false;
  final ready = ValueNotifier(false);

  static Future<int> createHost() async {
    final handle = await _channel.invokeMethod<int>('create');
    if (handle == null || handle == 0) throw StateError('surfaceRejected');
    return handle;
  }

  static Future<void> release(int handle) =>
      _channel.invokeMethod('release', [handle]);

  @override
  Future<void>? setSize({int? width, int? height}) => null;

  void setBounds(Rect bounds, {Rect? clip}) {
    if (_closed) return;
    _channel.invokeMethod<void>('rect', [
      hwnd,
      bounds.left.round(),
      bounds.top.round(),
      bounds.right.round(),
      bounds.bottom.round(),
      if (clip != null && clip != bounds) ...[
        clip.left.round(),
        clip.top.round(),
        clip.right.round(),
        clip.bottom.round(),
      ],
    ]);
  }

  // gpu-next can report a Dolby Vision input even when the corresponding
  // shader was not used. Inspect only passes for fresh video frames. A paused
  // first frame can have zero GPU timing samples even after being rendered.
  bool _hasReshapingPass() {
    try {
      final passes = jsonDecode(player.getProperty('vo-passes'));
      if (passes case {'fresh': final List fresh}) {
        return fresh.any(
          (pass) =>
              pass is Map &&
              pass['desc'] is String &&
              (pass['desc'] as String).split(', ').contains('reshaping'),
        );
      }
    } on FormatException {
      return false;
    }
    return false;
  }

  bool _hasDolbySignal() =>
      player.getProperty('video-params/colormatrix') == 'dolbyvision' &&
      player.getProperty('video-out-params/colormatrix') == 'dolbyvision' &&
      player.getProperty('video-out-params/primaries') == 'bt.2020' &&
      player.getProperty('video-out-params/gamma') == 'pq';

  bool _matchesFrame(DolbyPlayback? mode) {
    if (mode == null) {
      final gamma = player.getProperty('video-params/gamma');
      return gamma == 'pq' || gamma == 'hlg';
    }
    if (!mode.useBaseLayer) return _hasDolbySignal() && _hasReshapingPass();
    return player.getProperty('video-out-params/gamma') == mode.transfer &&
        player.getProperty('video-out-params/primaries') == 'bt.2020' &&
        player.getProperty('video-out-params/colormatrix') == 'bt.2020-ncl';
  }

  Future<bool> _useBaseLayer() async {
    final base = _mode?.baseFallback;
    if (base == null || _closed) return false;
    _mode = base;
    _reshapingVerified = false;
    try {
      // Append instead of replacing existing filters. The media and audio
      // streams stay open, preserving pause, subtitle state and playback time.
      await player.command(['vf', 'add', '@piliplus-bl:format=dolbyvision=no']);
      return !_closed;
    } catch (_) {
      return false;
    }
  }

  Future<String?> checkOutput(
    bool Function() current, {
    DolbyPlayback? dolbyMode,
  }) async {
    _mode = dolbyMode;
    final loading = Stopwatch()..start();
    final output = Stopwatch();
    while (!_closed && current()) {
      final tracks = player.getProperty('track-list/count');
      if (tracks.isNotEmpty && tracks != '0') {
        if (!output.isRunning) output.start();
        final frame =
            player.getProperty('current-vo') == 'gpu-next' &&
            player.getProperty('vo-configured') == 'yes' &&
            player.getProperty('video-frame-info/picture-type').isNotEmpty;
        if (frame &&
            (target != null || output.elapsedMilliseconds >= 600) &&
            _matchesFrame(_mode)) {
          display = await queryDisplay();
          if (_closed || !current()) return '已取消';
          // SDR tone mapping is also valid on an HDR desktop. PQ without
          // HDR confirmation is never exposed on an SDR monitor.
          if (!_safeTarget() && output.elapsedMilliseconds >= 600) {
            _setForceSdr(true);
          }
          if (_safeTarget() && _matchesFrame(_mode)) {
            _reshapingVerified = _mode?.useBaseLayer == false;
            ready.value = true;
            return null;
          }
        }
        if (frame &&
            _mode?.baseFallback != null &&
            output.elapsedMilliseconds > 600 &&
            !_matchesFrame(_mode)) {
          if (!await _useBaseLayer()) return '未能启用杜比视界兼容层';
          output.reset();
        }
        if (output.elapsed > const Duration(seconds: 4)) {
          if (!frame) return '输出或帧信息未确认';
          if (!_matchesFrame(_mode)) {
            return _mode?.useBaseLayer == false ? '未确认杜比视界重塑' : '色彩信号与预期不符';
          }
          return '无法确认当前屏幕的渲染目标';
        }
      }
      if (loading.elapsed > const Duration(seconds: 15)) return '视频加载超时';
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    return '已取消';
  }

  void watchDisplay(void Function(String) fallback) {
    void reject(String reason) {
      if (_closed) return;
      _mappingTimer?.cancel();
      _displayTimer?.cancel();
      _reshapingVerified = false;
      ready.value = false;
      setBounds(Rect.zero);
      _channel.setMethodCallHandler(null);
      fallback(reason);
    }

    if (_reshapingVerified) {
      _mappingTimer = Timer.periodic(const Duration(milliseconds: 500), (
        _,
      ) async {
        if (_closed ||
            _recovering ||
            !ready.value ||
            player.getProperty('seeking') == 'yes' ||
            player.getProperty('video-frame-info/picture-type').isEmpty ||
            _matchesFrame(_mode)) {
          return;
        }
        _recovering = true;
        ready.value = false;
        setBounds(Rect.zero);
        if (!await _useBaseLayer()) {
          reject('杜比视界动态映射已中断');
          return;
        }
        _mappingTimer?.cancel();
        final error = await checkOutput(() => !_closed, dolbyMode: _mode);
        if (_closed) return;
        _recovering = false;
        if (error != null) reject(error);
      });
    }

    // gpu-next negotiates the swapchain for the monitor containing the
    // video window. Allow it to settle on a move without reopening the URL.
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'displayChanged' || _closed) return;
      final epoch = ++_displayEpoch;
      _displayTimer?.cancel();
      _displayTimer = Timer(const Duration(milliseconds: 350), () async {
        for (var i = 0; i < 8; i++) {
          final next = await queryDisplay();
          if (_closed || epoch != _displayEpoch || _recovering) return;
          display = next;
          if (i == 0 && _forcedSdr && next['hdrActive'] == true) {
            _setForceSdr(false);
          } else if (_safeTarget()) {
            return;
          } else if (i == 3) {
            _setForceSdr(true);
          }
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
        if (!_closed && epoch == _displayEpoch && !_recovering) {
          reject('当前屏幕的渲染目标未确认');
        }
      });
    });
  }

  Future<void> close() async {
    if (_closed) return;
    setBounds(Rect.zero);
    _closed = true;
    _mappingTimer?.cancel();
    _displayTimer?.cancel();
    _channel.setMethodCallHandler(null);
    try {
      await player.stop();
      player.setProperty('vid', 'no');
      for (
        var i = 0;
        i < 30 && player.getProperty('current-vo').isNotEmpty;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      // Never destroy a window while mpv is still presenting into it.
      if (player.getProperty('current-vo').isEmpty) await release(hwnd);
    } finally {
      await player.dispose();
      id.dispose();
      rect.dispose();
      ready.dispose();
    }
  }
}

class WindowsVideoArea extends StatefulWidget {
  const WindowsVideoArea(this.output, {super.key});
  final WindowsOutput output;

  @override
  State<WindowsVideoArea> createState() => _WindowsVideoAreaState();
}

class _WindowsVideoAreaState extends State<WindowsVideoArea> {
  (Rect, Rect)? previous;

  // Keep the full swapchain size when a scrolling viewport clips the video.
  // Resizing the host to the intersection would scale the remaining picture.
  Rect visibleRect(RenderObject child, Rect bounds, double scale) {
    var visible = bounds;
    for (var parent = child.parent; parent != null; parent = child.parent) {
      final clip = parent.describeApproximatePaintClip(child);
      if (clip != null) {
        final global = MatrixUtils.transformRect(
          parent.getTransformTo(null),
          clip,
        );
        if (!global.isFinite) return Rect.zero;
        visible = visible.intersect(
          Rect.fromPoints(
            global.topLeft * scale,
            global.bottomRight * scale,
          ),
        );
        if (visible.isEmpty) return Rect.zero;
      }
      child = parent;
    }
    return visible;
  }

  void sync(Duration _) {
    if (!mounted) return;
    final box = context.findRenderObject() as RenderBox?;
    final view = View.of(context);
    final scale =
        RendererBinding.instance.renderViews
            .where((e) => e.flutterView == view)
            .firstOrNull
            ?.configuration
            .devicePixelRatio ??
        view.devicePixelRatio;
    final rect =
        box != null && box.attached && box.hasSize && widget.output.ready.value
        ? Rect.fromPoints(
            box.localToGlobal(Offset.zero) * scale,
            box.localToGlobal(box.size.bottomRight(Offset.zero)) * scale,
          )
        : Rect.zero;
    final clip = box != null && rect.isFinite && !rect.isEmpty
        ? visibleRect(box, rect, scale)
        : Rect.zero;
    final current = (clip.isEmpty ? Rect.zero : rect, clip);
    if (previous != current) {
      widget.output.setBounds(current.$1, clip: clip);
      previous = current;
    }
    // Observe subsequent layout/scroll frames without scheduling a new frame.
    WidgetsBinding.instance.addPostFrameCallback(sync);
  }

  @override
  void initState() {
    super.initState();
    widget.output.ready.addListener(invalidateBounds);
    WidgetsBinding.instance.addPostFrameCallback(sync);
  }

  void invalidateBounds() => previous = null;

  @override
  void dispose() {
    widget.output.ready.removeListener(invalidateBounds);
    widget.output.setBounds(Rect.zero);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.output.ready,
    builder: (_, ready, _) => CustomPaint(painter: _Hole(ready)),
  );
}

class _Hole extends CustomPainter {
  const _Hole(this.ready);
  final bool ready;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = const Color(0xff000000)
        ..blendMode = ready ? BlendMode.clear : BlendMode.src,
    );
  }

  @override
  bool shouldRepaint(_Hole oldDelegate) => oldDelegate.ready != ready;
}
