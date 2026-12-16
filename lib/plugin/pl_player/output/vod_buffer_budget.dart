import 'dart:async';
import 'dart:math' as math;

/// A per-demuxer budget for controlled iOS VOD experiments. EDL may create
/// multiple demuxers, so these values cannot bound total player memory.
final class VodBufferBudget {
  const VodBufferBudget._(this.forwardBytes, this.backBytes, this.seconds);

  final int forwardBytes;
  final int backBytes;
  final double seconds;
  static const _mib = 1024 * 1024;

  static VodBufferBudget? calculate({
    required int? videoBitrate,
    required int? audioBitrate,
    required double playbackSpeed,
  }) {
    if (videoBitrate == null ||
        videoBitrate <= 0 ||
        audioBitrate == null ||
        audioBitrate < 0 ||
        !playbackSpeed.isFinite ||
        playbackSpeed <= 0) {
      return null;
    }
    final bytesPerSecond = videoBitrate / 8 + audioBitrate / 8;
    final targetSeconds = 10 * playbackSpeed;
    const margin = 1.3;
    final forward = (bytesPerSecond * targetSeconds * margin)
        .clamp(4 * _mib, 32 * _mib)
        .ceil();
    final achievable = forward / bytesPerSecond / margin;
    return VodBufferBudget._(
      forward,
      4 * _mib,
      math.min(targetSeconds, achievable),
    );
  }

  Map<String, String> get options => {
    'cache': 'yes',
    'cache-secs': seconds.toStringAsFixed(3),
    'demuxer-hysteresis-secs': (seconds / 1.5).toStringAsFixed(3),
    'demuxer-max-bytes': '$forwardBytes',
    'demuxer-max-back-bytes': '$backBytes',
  };
}

/// A speed gesture can produce several updates in quick succession. Restrict
/// runtime writes to the open file so the next source cannot inherit them.
final class VodBufferSpeedUpdate {
  Timer? _pending;

  void cancel() {
    _pending?.cancel();
    _pending = null;
  }

  void schedule({
    required bool temporary,
    required bool Function() current,
    required Map<String, String> Function() options,
    required void Function(String key, String value) write,
  }) {
    cancel();
    if (temporary) return;
    _pending = Timer(const Duration(milliseconds: 750), () {
      _pending = null;
      if (!current()) return;
      for (final entry in options().entries) {
        if (entry.key == 'cache') continue;
        write('file-local-options/${entry.key}', entry.value);
      }
    });
  }
}

Map<String, String> vodBufferOptions({
  required Map<String, String> baseline,
  required bool enabled,
  required bool hasManualSettings,
  required int? videoBitrate,
  required int? audioBitrate,
  required double playbackSpeed,
}) {
  if (!enabled || hasManualSettings) return baseline;
  return VodBufferBudget.calculate(
        videoBitrate: videoBitrate,
        audioBitrate: audioBitrate,
        playbackSpeed: playbackSpeed,
      )?.options ??
      baseline;
}
