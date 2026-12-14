import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

const _channel = MethodChannel('piliplus/windows_hdr');

Future<Map<String, dynamic>> queryDisplay() async {
  if (Platform.isWindows) {
    try {
      return await _channel.invokeMapMethod<String, dynamic>('display') ?? {};
    } on PlatformException {
      return {};
    } on MissingPluginException {
      return {};
    }
  }
  return {};
}

/// Supplies the existing subtitle widget with its Player without allocating
/// a Flutter texture. The HWND is already available before opening the media.
class WindowsOutput extends PlatformVideoController {
  WindowsOutput(Player player, this.hwnd)
    : super(player, const VideoControllerConfiguration());

  final int hwnd;
  Timer? _displayTimer;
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

  void setBounds(Rect bounds) {
    if (_closed) return;
    _channel.invokeMethod<void>('rect', [
      hwnd,
      bounds.left.round(),
      bounds.top.round(),
      bounds.right.round(),
      bounds.bottom.round(),
    ]);
  }

  Future<String?> checkOutput(
    bool Function() current, {
    String? expectedTransfer,
  }) async {
    final loading = Stopwatch()..start();
    final output = Stopwatch();
    while (!_closed && current()) {
      if (player.getProperty('track-list/count').isNotEmpty &&
          player.getProperty('track-list/count') != '0') {
        if (!output.isRunning) output.start();
        // mpv reports PQ for a DV frame before format=dolbyvision=no.
        // The base layer reaching the renderer may instead be HLG (8.4).
        final input = player.getProperty(
          expectedTransfer == null
              ? 'video-params/gamma'
              : 'video-out-params/gamma',
        );
        final baseMatches =
            expectedTransfer == null ||
            (expectedTransfer == input &&
                player.getProperty('video-out-params/primaries') == 'bt.2020' &&
                player.getProperty('video-out-params/colormatrix') ==
                    'bt.2020-ncl');
        final target = player.getProperty('video-target-params/gamma');
        if (player.getProperty('current-vo') == 'gpu-next' &&
            (input == 'pq' || input == 'hlg') &&
            baseMatches &&
            target == 'pq' &&
            player.getProperty('video-target-params/primaries') == 'bt.2020' &&
            player.getProperty('vo-configured') == 'yes' &&
            player.getProperty('video-frame-info/picture-type').isNotEmpty) {
          final display = await queryDisplay();
          if (_closed || !current()) return '已取消';
          if (display['hdrActive'] != true) return '显示器未启用 HDR';
          // Decoded frame evidence only. This does not signal that DWM has
          // presented a frame or complete waitUntilFirstFrameRendered.
          ready.value = true;
          return null;
        }
        if (output.elapsed > const Duration(seconds: 4)) {
          if (!baseMatches) return '滤镜后兼容层色彩与预期不符';
          if (target != 'pq') return '未确认 PQ 渲染目标';
          return '输出或帧信息未确认';
        }
      }
      if (loading.elapsed > const Duration(seconds: 15)) return '视频加载超时';
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    return '已取消';
  }

  void watchDisplay(void Function(String) fallback) {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'displayChanged' || _closed) return;
      _displayTimer?.cancel();
      _displayTimer = Timer(const Duration(milliseconds: 350), () async {
        final display = await queryDisplay();
        if (!_closed &&
            (display['hdrActive'] != true ||
                player.getProperty('video-target-params/gamma') != 'pq')) {
          ready.value = false;
          _channel.setMethodCallHandler(null);
          fallback('显示模式已更改');
        }
      });
    });
  }

  Future<void> close() async {
    if (_closed) return;
    setBounds(Rect.zero);
    _closed = true;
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
  Rect? previous;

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
    if (rect.isFinite && previous != rect) {
      widget.output.setBounds(rect);
      previous = rect;
    }
    // Observe subsequent layout/scroll frames without scheduling a new frame.
    WidgetsBinding.instance.addPostFrameCallback(sync);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(sync);
  }

  @override
  void dispose() {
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
