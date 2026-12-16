import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/output/sdr_texture_size.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:media_kit/media_kit.dart';

/// An opt-in fixed-size A/B experiment. Channel completion is not allocation
/// acknowledgement. Only the native rectangle acknowledges a successful resize.
final class FixedSdrTextureExperiment {
  FixedSdrTextureExperiment({
    required this.maxEdge,
    required this.setSize,
    required this.rect,
    required this.isCurrent,
  }) {
    rect.addListener(_onRect);
  }

  final int maxEdge;
  final Future<void>? Function({int? width, int? height}) setSize;
  final ValueListenable<Rect?> rect;
  final bool Function() isCurrent;
  final sourceSize = ValueNotifier<Size?>(null);
  Timer? _timeout;
  Future<void> _writes = Future.value();
  Future<void>? _restoring;
  Completer<void>? _restoreAck;
  Size? _requested;
  bool _disabled = false;
  bool _disposed = false;
  String status = '等待源尺寸';

  void update(VideoParams params) {
    if (_disposed || !isCurrent()) return;
    final size = sourceDisplaySize(params.dw, params.dh, params.rotate ?? 0);
    if (size == null) return;
    sourceSize.value = size;
    if (_disabled) {
      _onRect();
      return;
    }
    final target = fixedSdrTextureSize(size, maxEdge);
    if (target == null || _requested == target) return;
    _requested = target;
    _timeout?.cancel();
    status = '等待原生尺寸确认';
    _writes = _writes.then((_) async {
      if (_disposed || _disabled || !isCurrent() || _requested != target) {
        return;
      }
      try {
        // Start the deadline before the channel call, which can itself stall.
        _timeout = Timer(
          const Duration(seconds: 2),
          () => unawaited(restore()),
        );
        await (setSize(
                  width: target.width.toInt(),
                  height: target.height.toInt(),
                ) ??
                Future<void>.value())
            .timeout(const Duration(seconds: 2));
        if (!_disposed && !_disabled && isCurrent()) _onRect();
      } catch (_) {
        unawaited(restore());
      }
    });
  }

  void _onRect() {
    if (_disposed || !isCurrent()) return;
    final current = rect.value;
    if (_disabled) {
      if (current != null && current.size == sourceSize.value) {
        status = '已确认恢复源尺寸';
        _finishRestoreWait();
      }
      return;
    }
    if (current != null && current.size == _requested) {
      _timeout?.cancel();
      status = '原生尺寸已确认';
    }
  }

  void _finishRestoreWait() {
    final ack = _restoreAck;
    _restoreAck = null;
    if (ack != null && !ack.isCompleted) ack.complete();
  }

  /// Stops this experiment for the session, including before PiP or Anime4K.
  Future<void> restore() {
    if (_restoring case final pending?) return pending;
    if (_disposed || _disabled) return Future<void>.value();
    _disabled = true;
    _timeout?.cancel();
    status = '已请求恢复源尺寸';
    // Platform method calls are sent in order. Bound the reply wait so a lost
    // reply cannot prevent the later restoration request from being sent.
    _writes = _writes.then((_) async {
      if (!_disposed && isCurrent()) {
        try {
          await (setSize() ?? Future<void>.value()).timeout(
            const Duration(seconds: 2),
          );
          if (_disposed || !isCurrent()) return;
          // The native worker may still be replacing a smaller pool after
          // the channel has replied. PiP needs the allocated dimensions.
          final current = rect.value;
          if (current == null || current.isEmpty || sourceSize.value == null) {
            status = '源尺寸恢复未确认';
            return;
          }
          if (current.size != sourceSize.value) {
            final ack = _restoreAck = Completer<void>();
            await ack.future.timeout(const Duration(seconds: 2));
          }
          _onRect();
        } catch (_) {
          status = '源尺寸恢复未确认';
        } finally {
          _finishRestoreWait();
        }
      }
    });
    return _restoring = _writes;
  }

  String get report =>
      'SDR 固定尺寸实验 · 上限 $maxEdge · $status · '
      '请求 ${_requested ?? '未确认'} · 实际 ${rect.value?.size ?? '未确认'}';

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timeout?.cancel();
    _finishRestoreWait();
    rect.removeListener(_onRect);
    sourceSize.dispose();
  }
}
