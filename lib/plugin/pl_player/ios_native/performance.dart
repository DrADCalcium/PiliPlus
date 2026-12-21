import 'package:PiliPlus/plugin/pl_player/hdr/backend_feature_bounds.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/options.dart';

enum IosFramePoint {
  avLayer('AVPlayerLayer 可显示'),
  edr('EDR 已呈现并通过校验'),
  sdr('SDR 首帧提交'),
  texture('纹理首帧就绪');

  const IosFramePoint(this.label);
  final String label;
}

/// No periodic polling. Only numbers from an explicit diagnostic request
/// cross this boundary. No URL, video id, chat text or engine log is retained.
final class IosPlaybackMetrics {
  IosPlaybackMetrics({required this.stage});

  final IosPlayerStage stage;
  final Stopwatch _clock = Stopwatch()..start();
  IosFramePoint? _point;
  int? _firstMs;
  bool _bound = false;
  static final _hits = <String, int>{};

  void frame(IosFramePoint point) {
    if (_point != null) return;
    _point = point;
    _firstMs = _clock.elapsedMilliseconds;
  }

  void retryOutput() {
    if (_bound) return;
    _point = null;
    _firstMs = null;
  }

  void bound(
    PlaybackBackend backend, {
    required bool nativeMpv,
    required bool listening,
  }) {
    if (_bound ||
        backend == PlaybackBackend.none ||
        backend == PlaybackBackend.avPlayerVerification) {
      return;
    }
    _bound = true;
    final key = listening
        ? (nativeMpv ? '原生听音频' : '兼容听音频')
        : backend.isAvPlayer
        ? 'AVPlayer'
        : nativeMpv
        ? '原生 mpv'
        : '旧 mpv';
    _hits.update(key, (count) => count + 1, ifAbsent: () => 1);
  }

  static int? _count(Object? value) =>
      value is num && value.isFinite && value >= 0 && value <= 0x7fffffff
      ? value.toInt()
      : null;

  String report({
    required PlaybackBackend backend,
    required int fallbacks,
    Map? engine,
    Map? overlay,
  }) {
    String count(Map? source, String key) =>
        _count(source?[key])?.toString() ?? '未测';
    final samples = engine?['seekMs'];
    final times = samples is List
        ? samples.take(60).map(_count).whereType<int>().toList()
        : <int>[];
    final last = times.lastOrNull;
    times.sort();
    final p95 = times.length < 30
        ? null
        : times[(times.length * .95).ceil() - 1];
    final sync = engine?['avsync'];
    final av = backend.isAvPlayer;
    return [
      'iOS ${stage.name} · ${backend.label} · 本次回退记录 $fallbacks 条',
      if (_hits.isNotEmpty)
        '本次启动累计初始化 · ${_hits.entries.map((e) => '${e.key} ${e.value}').join(' · ')}',
      if (_point case final point?)
        '从本次打开到${point.label} $_firstMs ms'
      else
        '首帧未测',
      if (engine != null) ...[
        '${av ? 'AVPlayer 定位完成' : 'mpv 定位后恢复'} ${count(engine, 'seekCount')} 次'
            '${last == null ? '' : ' · 最近 $last ms'}'
            '${p95 == null ? '' : ' · 最近 ${times.length} 次 P95 $p95 ms'}',
        if (av) ...[
          '播放停顿通知 ${count(engine, 'stallNotifications')} 次',
          '最近一段系统访问日志 · 丢帧 ${count(engine, 'logDrops')} · 卡顿 ${count(engine, 'logStalls')}',
        ] else ...[
          'mpv 输出丢帧 ${count(engine, 'frame-drop-count')} · 解码丢帧 ${count(engine, 'decoder-frame-drop-count')}',
          '错时帧 ${count(engine, 'mistimed-frame-count')} · 延迟帧 ${count(engine, 'vo-delayed-frame-count')}'
              '${sync is num && sync.isFinite && sync.abs() <= 3600 ? ' · 音画偏移 ${(sync * 1000).round()} ms' : ''}',
        ],
      ],
      if (overlay != null) ...[
        '当前弹幕层 · 入队 ${count(overlay, 'queued')} · 已显示 ${count(overlay, 'placed')} · 当前 ${count(overlay, 'visible')}',
        '排布未显示 ${count(overlay, 'blocked')} · 过期 ${count(overlay, 'expired')} · 主线程绘字 ${count(overlay, 'mainRasters')} 次',
      ],
    ].join('\n');
  }
}
