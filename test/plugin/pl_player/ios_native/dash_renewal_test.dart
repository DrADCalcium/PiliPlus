import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/models/dash_source.dart';
import 'package:flutter_test/flutter_test.dart';

DashTrackSource _track(int id, String host, {String? codec, String? index}) =>
    DashTrackSource(
      id: id,
      codecid: id == 30280 ? 0 : 12,
      codec: codec ?? (id == 30280 ? 'mp4a.40.2' : 'dvh1.08.06'),
      bandwidth: 500000,
      initialization: '0-200',
      indexRange: index ?? '201-401',
      uris: [Uri.https(host, 'track-$id')],
    );

DashTrackPair _pair(String host) =>
    (video: _track(126, host), audio: _track(30280, host));

void main() {
  const host = 'video.bilivideo.com';
  final original = _pair(host);
  final next = _pair('mirror.bilivideo.cn');
  late bool current;
  late bool visible;
  late int reserved;
  late int loaded;
  late Future<DashTrackPair> Function() refresh;
  late DashSource source;

  setUp(() {
    current = visible = true;
    reserved = loaded = 0;
    refresh = () async => next;
    source = DashSource(
      video: original.video,
      audio: original.audio,
      playbackId: 41,
      cid: 123,
      duration: const Duration(minutes: 10),
      isSessionValid: () => current,
      reserveRenewal: ({required bool retryOnReopen}) =>
          visible && (retryOnReopen || ++reserved == 1),
      renewPair: () {
        ++loaded;
        return refresh();
      },
    );
  });

  test(
    'one foreground response supplies the original Dolby and AAC pair',
    () async {
      visible = false;
      await expectLater(source.renewTrack(false), throwsStateError);
      expect(loaded, 0);
      expect(reserved, 0);
      source.beginForegroundReopen();
      visible = true;
      final both = await Future.wait([
        source.renewTrack(false),
        source.renewTrack(true),
      ]);
      source.finishForegroundReopen();
      expect(both, [next.audio.uris, next.video.uris]);
      expect(loaded, 1);
      expect(reserved, 1);
      expect(source.activeTracks, next);
      expect(source.video, same(original.video));
      expect(
        source.headersFor(next.video.uris.single).keys,
        unorderedEquals(['user-agent', 'referer']),
      );
      expect(
        source.headersFor(Uri.https('unrelated.bilivideo.cn', '/')),
        isEmpty,
      );
      expect(source.headersFor(Uri.https('example.com', '/')), isEmpty);
    },
  );

  test('renewal rejection during re-open cannot loop or invalidate the previous pair', () async {
    await source.renewTrack(true);
    source.beginForegroundReopen();
    refresh = () async => throw TimeoutException('offline');
    for (var i = 0; i < 3; ++i) {
      await expectLater(source.renewTrack(i.isEven), throwsStateError);
    }
    source.finishForegroundReopen();
    expect(loaded, 2);
    expect(reserved, 1);
    expect(source.activeTracks, next);
  });

  test(
    'a successful reopen cannot leave an unused extra renewal behind',
    () async {
      await source.renewTrack(true);
      source
        ..beginForegroundReopen()
        ..finishForegroundReopen();
      await expectLater(source.renewTrack(false), throwsStateError);
      expect(loaded, 1);
      expect(source.activeTracks, next);
    },
  );

  test(
    'a later lock can still recover after an earlier reopen needed no renewal',
    () async {
      await source.renewTrack(true);
      source
        ..beginForegroundReopen()
        ..finishForegroundReopen();
      expect(loaded, 1);
      final latest = _pair('new.bilivideo.com');
      refresh = () async => latest;
      source.beginForegroundReopen();
      visible = false;
      await expectLater(source.renewTrack(true), throwsStateError);
      expect(loaded, 1);
      visible = true;
      await Future.wait([source.renewTrack(true), source.renewTrack(false)]);
      source.finishForegroundReopen();
      expect(loaded, 2);
      expect(reserved, 1);
      expect(source.activeTracks, latest);
    },
  );

  test('a stale request cannot replace fresh URLs or a new episode', () async {
    final old = Completer<DashTrackPair>();
    refresh = () => old.future;
    final stale = source.renewTrack(true);
    source.beginForegroundReopen();
    refresh = () async => next;
    expect(await source.renewTrack(false), next.audio.uris);
    old.complete(_pair('earlier.bilivideo.cn'));
    await expectLater(stale, throwsStateError);
    expect(source.activeTracks, next);
    current = false;
    await expectLater(source.renewTrack(true), throwsStateError);
    expect(loaded, 2);
  });

  test('switching page during renewal discards both tracks', () async {
    refresh = () async {
      current = false;
      return next;
    };
    await expectLater(source.renewTrack(true), throwsStateError);
    expect(source.renewedTracks, isNull);
  });

  for (final (name, replacement) in [
    ('lower quality', (video: _track(80, host), audio: next.audio)),
    (
      'codec change',
      (video: _track(126, host, codec: 'hev1'), audio: next.audio),
    ),
    (
      'different index',
      (video: _track(126, host, index: '201-402'), audio: next.audio),
    ),
    ('different audio', (video: next.video, audio: _track(30216, host))),
    ('unrelated CDN', (video: next.video, audio: _track(30280, 'example.com'))),
  ]) {
    test('reject $name without switching either track', () async {
      refresh = () async => replacement;
      await expectLater(source.renewTrack(true), throwsStateError);
      expect(source.activeTracks, original);
      expect(source.headersFor(next.video.uris.single), isEmpty);
    });
  }
}
