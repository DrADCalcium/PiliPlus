import 'package:PiliPlus/plugin/pl_player/hdr/backend_feature_bounds.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/options.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/performance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('playback diagnostics record only the first source milestone and explicit numeric fields', () {
    final metrics = IosPlaybackMetrics(stage: IosPlayerStage.avplayer)
      ..frame(IosFramePoint.avLayer)
      ..frame(IosFramePoint.sdr)
      ..bound(
        PlaybackBackend.avPlayerFormal,
        nativeMpv: false,
        listening: false,
      )
      ..bound(PlaybackBackend.texture, nativeMpv: false, listening: false);
    final result = metrics.report(
      backend: PlaybackBackend.avPlayerFormal,
      fallbacks: 0,
      engine: {
        'logStalls': -1,
        'logDrops': 0,
        'stallNotifications': 2,
        'seekMs': [9, 23, -1, double.nan, 'private'],
        'seekCount': 2,
        'uri': 'https://private.invalid',
      },
      overlay: {'placed': 45, 'queued': 86, 'blocked': 41, 'text': 'private'},
    );
    expect(result, contains('AVPlayerLayer 可显示'));
    expect(result, isNot(contains('SDR 首帧提交')));
    expect(result, isNot(contains('旧 mpv')));
    expect(result, contains('最近 23 ms'));
    expect(result, isNot(contains('P95')));
    expect(result, contains('丢帧 0 · 卡顿 未测'));
    expect(result, contains('已显示 45'));
    expect(result, isNot(contains('private')));
  });

  test(
    'mpv counters retain their own units and seek P95 needs thirty completions',
    () {
      final metrics = IosPlaybackMetrics(stage: IosPlayerStage.legacy);
      final result = metrics.report(
        backend: PlaybackBackend.iosMpvEdr,
        fallbacks: 1,
        engine: {
          'seekMs': List.generate(30, (i) => 30 - i),
          'seekCount': 30,
          'avsync': -0.025,
          'frame-drop-count': 4,
          'decoder-frame-drop-count': 3,
          'logDrops': 124,
        },
      );
      expect(result, contains('P95 29 ms'));
      expect(result, contains('音画偏移 -25 ms'));
      expect(result, contains('输出丢帧 4 · 解码丢帧 3'));
      expect(result, isNot(contains('124')));
    },
  );
}
