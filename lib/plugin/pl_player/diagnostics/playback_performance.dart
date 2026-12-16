import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:ui';

import 'package:PiliPlus/plugin/pl_player/hdr/diagnostics_sanitizer.dart';
import 'package:flutter/widgets.dart';

enum DecoderKind { unknown, software, hardware, hardwareCopy }

DecoderKind decoderKind(String? actual) {
  final value = actual?.trim();
  if (value == null ||
      value.isEmpty ||
      value == 'auto' ||
      value == 'auto-safe') {
    return DecoderKind.unknown;
  }
  if (value == 'no') return DecoderKind.software;
  return value.endsWith('-copy')
      ? DecoderKind.hardwareCopy
      : DecoderKind.hardware;
}

String decoderDescription(String? actual) => switch (decoderKind(actual)) {
  DecoderKind.unknown => '未确认',
  DecoderKind.software => '软件解码 (no)',
  DecoderKind.hardware => '硬件解码 ($actual)',
  DecoderKind.hardwareCopy => '硬件解码并拷贝 ($actual)',
};

/// Bounded, opt-in observations. Flutter timings describe rendered Flutter
/// frames, and cannot establish how many video frames reached the display.
final class PlaybackPerformanceDiagnostics with WidgetsBindingObserver {
  PlaybackPerformanceDiagnostics({
    required this.readProperty,
    required this.isCurrent,
    required this.isActive,
    required this.requestedDecoder,
    this.enabled = const bool.fromEnvironment('PILIPLUS_PLAYER_DIAGNOSTICS'),
    this.interval = const Duration(seconds: 2),
  });

  final String Function(String) readProperty;
  final bool Function() isCurrent;
  final bool Function() isActive;
  final String? requestedDecoder;
  final bool enabled;
  final Duration interval;
  static const maxFrames = 240;
  static const properties = [
    'hwdec-current',
    'video-params/w',
    'video-params/h',
    'video-params/pixelformat',
    'video-params/hw-pixelformat',
    'video-out-params/pixelformat',
    'video-out-params/hw-pixelformat',
    'container-fps',
    'estimated-vf-fps',
    'display-fps',
    'display-sync-active',
    'video-sync',
    'correct-downscaling',
    'sigmoid-upscaling',
    'cache-secs',
    'demuxer-hysteresis-secs',
    'demuxer-max-bytes',
    'demuxer-max-back-bytes',
    'decoder-frame-drop-count',
    'frame-drop-count',
    'mistimed-frame-count',
    'vo-delayed-frame-count',
    'avsync',
    'demuxer-cache-duration',
    'demuxer-cache-state/fw-bytes',
    'demuxer-cache-state/total-bytes',
    'scale',
    'dscale',
    'dither',
    'deband',
    'temporal-dither',
  ];

  Timer? _timer;
  bool _started = false;
  bool _foreground = true;
  final _frames = Queue<({int build, int raster})>();
  final _values = <String, String?>{};
  DecoderKind _lastDecoder = DecoderKind.unknown;
  int hardwareToSoftware = 0;
  int samples = 0;
  int propertyErrors = 0;
  int sampleMicros = 0;
  int flutterFrames = 0;
  int? rssBytes;

  int get retainedFrames => _frames.length;
  Map<String, String?> get values => Map.unmodifiable(_values);

  void start() {
    if (!enabled || _started) return;
    _started = true;
    final binding = WidgetsBinding.instance;
    final state = binding.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    binding
      ..addObserver(this)
      ..addTimingsCallback(_onTimings);
    _timer = Timer.periodic(interval, (_) => sample());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
  }

  bool get _canCollect =>
      enabled && _started && _foreground && isCurrent() && isActive();

  void _onTimings(List<FrameTiming> timings) {
    if (!_canCollect) return;
    for (final timing in timings) {
      recordFrame(
        buildMicros: timing.buildDuration.inMicroseconds,
        rasterMicros: timing.rasterDuration.inMicroseconds,
      );
    }
  }

  void recordFrame({required int buildMicros, required int rasterMicros}) {
    if (!_canCollect) return;
    flutterFrames++;
    _frames.add((build: buildMicros, raster: rasterMicros));
    if (_frames.length > maxFrames) _frames.removeFirst();
  }

  void sample() {
    if (!_canCollect) return;
    final watch = Stopwatch()..start();
    for (final key in properties) {
      try {
        final value = readProperty(key).trim();
        final clean = DiagnosticsSanitizer.sanitize(value);
        _values[key] = clean.isEmpty
            ? null
            : clean.substring(0, clean.length.clamp(0, 96));
      } catch (_) {
        _values[key] = null;
        propertyErrors++;
      }
    }
    // hwdec-current=no before video initialization is not a fallback.
    if (number('video-params/w') case final width? when width > 0) {
      final kind = decoderKind(_values['hwdec-current']);
      if ((_lastDecoder == DecoderKind.hardware ||
              _lastDecoder == DecoderKind.hardwareCopy) &&
          kind == DecoderKind.software) {
        hardwareToSoftware++;
      }
      if (kind != DecoderKind.unknown) _lastDecoder = kind;
    }
    try {
      rssBytes = ProcessInfo.currentRss;
    } catch (_) {
      rssBytes = null;
    }
    samples++;
    sampleMicros += watch.elapsedMicroseconds;
  }

  double? number(String key) {
    final value = double.tryParse(_values[key] ?? '');
    return value != null && value.isFinite ? value : null;
  }

  String _p95(bool build) {
    if (_frames.isEmpty) return '未确认';
    final values = _frames.map((e) => build ? e.build : e.raster).toList()
      ..sort();
    return (values[(values.length * .95).ceil() - 1] / 1000).toStringAsFixed(2);
  }

  String get report {
    final lines = [
      '性能诊断 已开启 · 样本 $samples · 属性读取异常 $propertyErrors',
      '解码请求 ${requestedDecoder ?? 'no'} · '
          '实际 ${decoderDescription(_values['hwdec-current'])}',
      '已观测硬解转软解 $hardwareToSoftware 次（原因未确认）',
      'Flutter 帧 $flutterFrames · 最近 ${_frames.length} 帧 '
          'build/raster P95 ${_p95(true)}/${_p95(false)} ms',
      'RSS ${rssBytes == null ? '未确认' : '${(rssBytes! / 1048576).toStringAsFixed(1)} MiB'} · '
          '属性采样累计 ${(sampleMicros / 1000).toStringAsFixed(2)} ms',
      ...properties.map((key) => '$key ${_values[key] ?? '未确认'}'),
      'CPU/GPU/能耗、原生回调次数及实际呈现帧率需由平台工具测量',
    ];
    return DiagnosticsSanitizer.sanitize(lines.join('\n'));
  }

  void dispose() {
    if (!_started) return;
    _started = false;
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance
      ..removeObserver(this)
      ..removeTimingsCallback(_onTimings);
  }
}
