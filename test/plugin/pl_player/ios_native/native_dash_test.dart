import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_tracks.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/models/dash_source.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/selected_dash_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

// Keep the real range parser and HTTP body reader. Only redirect the upstream
// socket to the fixture server. No account or outside CDN access.
final class _LocalClient extends HttpOverrides {}

final class _Upstream implements HttpClient {
  _Upstream(this.client, this.port);
  final HttpClient client;
  final int port;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) =>
      client.openUrl(method, Uri.http('127.0.0.1:$port', url.path));
  @override
  void close({bool force = false}) => client.close(force: force);
  @override
  set connectionTimeout(Duration? value) => client.connectionTimeout = value;
  @override
  set autoUncompress(bool value) => client.autoUncompress = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('piliplus/native-dash');
  final messenger = binding.defaultBinaryMessenger;
  late RangeFixture video;
  late RangeFixture audio;
  late HttpServer server;
  late int reads;
  late List<String> requests;
  late bool expireAfterIndex;
  late List<MethodCall> calls;
  String? url;
  late bool cancelled;

  setUp(() async {
    video = RangeFixture('pq');
    audio = RangeFixture('aac');
    reads = 0;
    requests = [];
    expireAfterIndex = false;
    cancelled = false;
    calls = [];
    url = 'http://127.0.0.1:1234/${'a' * 64}/master.m3u8';
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'open') return url;
      return null;
    });
    server = (await HttpServer.bind(InternetAddress.loopbackIPv4, 0))
      ..listen((request) async {
        reads++;
        requests.add(request.uri.path);
        final range = request.headers.value('range')!;
        if (request.uri.path == '/outage-pq' && !range.startsWith('bytes=0-')) {
          request.response.statusCode = HttpStatus.serviceUnavailable;
          await request.response.close();
          return;
        }
        if (request.uri.path.startsWith('/expired') &&
            (!expireAfterIndex || !range.startsWith('bytes=0-'))) {
          request.response.statusCode = HttpStatus.forbidden;
          await request.response.close();
          return;
        }
        final source = request.uri.path.endsWith(video.name) ? video : audio;
        final bounds = range.substring(6).split('-').map(int.parse).toList();
        final bytes = await source.read(bounds.first, bounds.last);
        request.response
          ..statusCode = 206
          ..headers.set(
            'content-range',
            'bytes ${bounds.first}-${bounds.last}/${source.bytes.length}',
          )
          ..headers.contentType = ContentType('video', 'mp4')
          ..contentLength = bytes.length
          ..add(bytes);
        await request.response.close();
      });
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await server.close(force: true);
  });

  Future<DashSystemPrepareResult> prepare({
    String videoPath = 'pq',
    double rate = 25,
  }) {
    final real = _LocalClient().createHttpClient(null)
      ..findProxy = (_) => 'DIRECT';
    addTearDown(() => real.close(force: true));
    return HttpOverrides.runZoned(
      () => prepareDashSystemInput(
        videoUris: [Uri.https('a.bilivideo.com', videoPath)],
        audioUris: [Uri.https('a.bilivideo.com', 'aac')],
        videoInitialization: video.initialization,
        videoIndexRange: video.indexRange,
        audioInitialization: audio.initialization,
        audioIndexRange: audio.indexRange,
        videoBandwidth: 24000,
        audioBandwidth: 32000,
        frameRate: rate,
        headersFor: (_) => {
          'Cookie': 'forbidden-test',
          'User-Agent': 'test',
          'Referer': 'https://www.bilibili.com/',
        },
        renewTrack: (isVideo) => [
          Uri.https('b.bilivideo.com', isVideo ? 'pq' : 'aac'),
        ],
        isCancelled: () => cancelled,
        useSwift: true,
        isLocalVerification: false,
      ),
      createHttpClient: (_) => _Upstream(real, server.port),
    );
  }

  Future<Object?> callback(String method, Map<String, Object?> args) async {
    final result = Completer<Object?>();
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(method, args)),
      (data) {
        result.complete(
          data == null ? null : channel.codec.decodeEnvelope(data),
        );
      },
    );
    return result.future;
  }

  Future<DashSystemPrepareResult> cached(String name, {bool verify = false}) =>
      prepareCachedDashSystemInput(
        video: File('test/fixtures/ios/$name.mp4'),
        audio: File('test/fixtures/ios/aac.mp4'),
        isLocalVerification: verify,
        isCancelled: () => cancelled,
      );

  test(
    '1080p60 online and cache match the selection and original CDN identity',
    () async {
      video = RangeFixture('avc60');
      audio = RangeFixture('silence');
      final selection = TrackSelection(
        125,
        VideoItem(
          id: 116,
          quality: VideoQuality.fromCode(116),
          width: 1920,
          height: 1080,
          codecs: 'avc1.64002A',
          frameRate: '60',
        ),
      );
      for (final offline in [false, true]) {
        final result = offline
            ? await prepareCachedDashSystemInput(
                video: File('test/fixtures/ios/avc60.mp4'),
                audio: File('test/fixtures/ios/silence.mp4'),
                isLocalVerification: false,
                isCancelled: () => cancelled,
                frameRate: 60,
              )
            : await prepare(videoPath: 'avc60', rate: 60);
        addTearDown(result.input.dispose);
        expect(reads, 4);
        expect(
          SystemTracks.matches(
            selection,
            const PlaybackCapabilities(iosMajor: 15),
            result.input,
            audioCodec: 'mp4a.40.2',
          ),
          isTrue,
        );
        final args =
            calls.lastWhere((c) => c.method == 'open').arguments as Map;
        final track = args['video'] as Map;
        expect(
          track['original'],
          video.bytes.sublist(0, track['indexOffset'] as int),
        );
        expect(track['initialization'], result.videoTrack.initBytes);
        expect(track['initialization'], isNot(equals(track['original'])));
        expect(track['pts'], 528);
        expect(track['dts'], 0);
        expect(result.diagnostics, contains('音视频起始时差 0 微秒'));
        expect(args['manifests']['master.m3u8'], contains('FRAME-RATE=60.000'));
        await result.input.dispose();
      }
    },
  );

  test(
    'offline BT.709 AVC / AAC control uses the same bounded probe',
    () async {
      final result = await cached('avc');
      addTearDown(result.input.dispose);
      expect(result.videoTrack.sampleEntry, 'avc1');
      expect(result.videoTrack.width, 160);
      expect(result.videoTrack.height, 96);
      expect(result.videoTrack.segments, hasLength(2));
      expect(result.videoTrack.videoRange, isNot(anyOf('PQ', 'HLG')));
      expect(result.audioTrack.sampleRate, 48000);
    },
  );
  test(
    'offline PQ and HLG use their own index without HTTP or credentials',
    () async {
      for (final name in ['pq', 'hlg']) {
        final result = await cached(name, verify: name == 'hlg');
        final input = result.input;
        try {
          expect(input.isLocalVerification, name == 'hlg');
          expect(input.label, contains('离线'));
          expect(result.videoTrack.videoRange, name.toUpperCase());
          expect(result.audioTrack.sampleRate, 48000);
          final args = calls.last.arguments as Map;
          expect(args['offline'], true);
          expect(args['video']['count'], 2);
          expect(args['video']['path'], endsWith('$name.mp4'));
          expect(args['audio']['path'], endsWith('aac.mp4'));
          expect(args['audio']['endpoints'], isNull);
          expect(args['video']['endpoints'], isNull);
          expect(result.diagnostics, isNot(contains('fixtures')));
          expect(input.channelArguments, {'manifestUrl': url});
          expect(reads, 0);
        } finally {
          await input.dispose();
        }
      }
    },
  );

  test(
    'unindexed, truncated, missing or cancelled caches never open a lease',
    () async {
      await expectLater(cached('sdr'), throwsA(isA<FormatException>()));
      await expectLater(
        cached('missing'),
        throwsA(isA<DashTransportException>()),
      );
      final dir = await Directory.systemTemp.createTemp('dash_test');
      addTearDown(() => dir.delete(recursive: true));
      final partial = await File('${dir.path}/fragment.m4s').writeAsBytes(
        video.bytes.take(25).toList(),
      );
      await expectLater(
        prepareCachedDashSystemInput(
          video: partial,
          audio: File('test/fixtures/ios/aac.mp4'),
          isLocalVerification: false,
          isCancelled: () => false,
        ),
        throwsA(isA<FormatException>()),
      );
      cancelled = true;
      await expectLater(cached('pq'), throwsA(isA<DashTransportException>()));
      expect(calls, isEmpty);
      expect(reads, 0);
    },
  );

  group('native segment requests', () {
    const av = MethodChannel('piliplus/avplayer');
    const events = MethodChannel('piliplus/avplayer/events');
    late SystemPlayerSession session;
    late int id;
    late int healthReads;

    Future<void> event(
      String name, [
      Map<String, Object> values = const {},
    ]) async {
      await messenger.handlePlatformMessage(
        events.name,
        events.codec.encodeSuccessEnvelope({
          'session': session.id,
          'event': name,
          ...values,
        }),
        (_) {},
      );
    }

    Future<void> rejectTail() async {
      await callback('failure', {
        'id': id,
        'kind': 'contentMismatch',
        'video': true,
        'segment': 4,
        'check': 'timing',
      });
      await Future<void>.value();
    }

    setUp(() async {
      final source = await prepareCachedDashSystemInput(
        video: File('test/fixtures/ios/portrait60.mp4'),
        audio: File('test/fixtures/ios/silence24.mp4'),
        frameRate: 60,
        isCancelled: () => false,
        isLocalVerification: false,
      );
      id = calls.last.arguments['id'] as int;
      session = SystemPlayerSession.create(source.input, Object());
      healthReads = 0;
      messenger
        ..setMockMethodCallHandler(events, (_) async => null)
        ..setMockMethodCallHandler(av, (call) async {
          if (call.method == 'open') {
            await event('ready', {'duration': 23700, 'position': 4000});
            await event('layer', {'readyForDisplay': true});
          } else if (call.method == 'playbackHealth') {
            healthReads++;
            return {
              'ready': true,
              'layerReady': true,
              'waiting': true,
              'position': 4000,
            };
          }
          return true;
        });
      final host = (session.buildView() as IgnorePointer).child as UiKitView;
      host.onPlatformViewCreated!(42);
    });
    tearDown(() async {
      await session.release();
      messenger
        ..setMockMethodCallHandler(av, null)
        ..setMockMethodCallHandler(events, null);
    });

    test(
      'pause, resume and finish despite an abandoned tail prefetch',
      () async {
        await session.open();
        await rejectTail();
        expect(session.ready, isTrue);
        await event('playing', {'playing': true});
        await event('position', {'position': 5500});
        await event('position', {'position': 21000});
        await event('completed');
        expect(session.state.completed, isTrue);
        expect(session.state.error, isNull);
        expect(healthReads, 0);
      },
    );

    test(
      'a real item failure retains the exact track, segment and check',
      () async {
        await session.open();
        await event('playing', {'playing': true});
        await rejectTail();
        expect(session.state.error, isNull);
        await event('error', {'code': 'playback', 'message': '系统播放器播放中断'});
        expect(session.state.failureKind, DashFailureKind.contentMismatch);
        expect(session.state.error, '分片内容不一致 · 视频轨 · 第 5 段 · 时间轴');
      },
    );

    test('successful rebuffer clears a rejected audio request', () async {
      await session.open();
      await callback('failure', {
        'id': id,
        'kind': 'upstreamTimeout',
        'video': false,
        'segment': 1,
      });
      await event('buffer', {'buffer': 15000});
      await event('error', {'code': 'item', 'message': '播放器错误'});
      expect(session.state.failureKind, isNull);
      expect(session.state.error, '播放器错误');
    });

    test(
      'seek clears an old rejection before an unrelated item failure',
      () async {
        await session.open();
        await rejectTail();
        expect(await session.seek(const Duration(seconds: 12)), isTrue);
        await event('error', {'code': 'item', 'message': '播放器错误'});
        expect(session.state.failureKind, isNull);
        expect(session.state.error, '播放器错误');
      },
    );

    test('untrusted callbacks cannot inject diagnostic fields', () async {
      await session.open();
      await callback('failure', {
        'id': id,
        'kind': 'contentMismatch',
        'video': 'private',
        'segment': -1,
        'status': 'private',
        'check': 'https://private.example.org',
      });
      await Future<void>.value();
      expect(session.state.error, '分片内容不一致');
      expect(session.state.failureStatusCode, isNull);
    });

    testWidgets('only a continuous active stall can time out a request', (
      tester,
    ) async {
      // Subscribe inside the test clock so queued platform events and their
      // stall timers advance with pump(), including across pauses.
      await session.open();
      await event('buffering', {'buffering': true});
      await rejectTail();
      await tester.pump(const Duration(seconds: 20));
      expect(session.state.error, isNull);
      await event('playing', {'playing': true});
      await tester.pump(const Duration(seconds: 10));
      await event('playing', {'playing': false});
      await tester.pump(const Duration(seconds: 20));
      expect(healthReads, 0);
      await event('playing', {'playing': true});
      await tester.pump(const Duration(seconds: 16));
      expect(healthReads, 1);
      expect(session.state.failureKind, DashFailureKind.contentMismatch);
    });
  });

  test(
    'a failed seek after release cannot report a fault on the next session',
    () async {
      final prepared = await cached('pq');
      final session = SystemPlayerSession.create(prepared.input, Object());
      final entered = Completer<void>();
      final finish = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'seek') {
          entered.complete();
          await finish.future;
          throw PlatformException(code: 'cancelled');
        }
        return null;
      });
      final result = session.seek(const Duration(seconds: 1));
      await entered.future;
      final closed = session.release();
      finish.complete();
      expect(await result, isFalse);
      await closed;
      expect(session.state.error, isNull);
      expect(await session.seek(Duration.zero), isFalse);
    },
  );

  test(
    'an outage after the index stays a network error without renewal',
    () async {
      await expectLater(
        prepare(videoPath: 'outage-pq'),
        throwsA(
          isA<DashTransportException>()
              .having((e) => e.kind, 'kind', DashFailureKind.upstreamStatus)
              .having(
                (e) => e.statusCode,
                'status',
                HttpStatus.serviceUnavailable,
              )
              .having((e) => e.video, 'video', isTrue),
        ),
      );
      expect(requests, isNot(contains('/pq')));
      expect(calls, isEmpty);
    },
  );

  for (final (useSwift, moveCdn, lateExpiry) in [
    (true, true, false),
    (true, false, false),
    (true, true, true),
    (false, true, false),
  ]) {
    test(
      'HDR on return refreshes both tracks after a 403, new CDN=$moveCdn, '
      'Swift=$useSwift, after metadata=$lateExpiry',
      () async {
        expireAfterIndex = lateExpiry;
        DashTrackSource track(RangeFixture fixture, String host, String path) =>
            DashTrackSource(
              id: fixture == video ? 125 : 30280,
              codecid: fixture == video ? 12 : 0,
              codec: fixture == video ? 'hev1' : 'mp4a.40.2',
              bandwidth: fixture == video ? 24000 : 32000,
              initialization: fixture.initialization,
              indexRange: fixture.indexRange,
              uris: [Uri.https(host, path)],
              frameRate: fixture == video ? 25 : null,
            );
        const old = 'a.bilivideo.com';
        final fresh = moveCdn ? 'b.bilivideo.com' : old;
        var refreshes = 0;
        var reservations = 0;
        final source = DashSource(
          playbackId: 1,
          cid: 1,
          duration: const Duration(seconds: 2),
          video: track(video, old, 'expired-pq'),
          audio: track(
            audio,
            old,
            moveCdn && !lateExpiry ? 'expired-aac' : 'old-aac',
          ),
          reserveRenewal: ({required bool retryOnReopen}) =>
              retryOnReopen || ++reservations == 1,
          renewPair: () async {
            if (++refreshes == 1) throw TimeoutException('suspended');
            return (
              video: track(video, fresh, 'pq'),
              audio: track(audio, fresh, 'aac'),
            );
          },
        );
        Future<DashSystemPrepareResult> reopen() => HttpOverrides.runZoned(
          () => prepareSelectedDashInput(
            source,
            isCancelled: () => cancelled,
            useSwift: useSwift,
          ),
          createHttpClient: (_) => _Upstream(
            _LocalClient().createHttpClient(null)..findProxy = (_) => 'DIRECT',
            server.port,
          ),
        );
        await expectLater(source.renewTrack(true), throwsStateError);
        source.beginForegroundReopen();
        final prepared = await reopen();
        source.finishForegroundReopen();
        addTearDown(prepared.input.dispose);
        expect(requests, contains('/expired-pq'));
        expect(refreshes, 2);
        expect(reservations, 1);
        expect(prepared.videoTrack.videoRange, 'PQ');
        if (useSwift) {
          final args =
              calls.lastWhere((c) => c.method == 'open').arguments as Map;
          for (final (name, path) in [('video', 'pq'), ('audio', 'aac')]) {
            final endpoint = args[name]['endpoints'].single as Map;
            expect(endpoint['address'], 'https://$fresh/$path');
            expect(
              (endpoint['headers'] as Map).keys,
              unorderedEquals(['user-agent', 'referer']),
            );
          }
        } else {
          final client = _LocalClient().createHttpClient(null)
            ..findProxy = (_) => 'DIRECT';
          addTearDown(() => client.close(force: true));
          final url = Uri.parse(
            prepared.input.channelArguments['manifestUrl'] as String,
          );
          requests.clear();
          for (final name in ['video', 'audio']) {
            final req = await client.getUrl(url.resolve('$name-0.m4s'));
            final res = await req.close();
            expect(res.statusCode, HttpStatus.ok);
            await res.drain<void>();
          }
          expect(requests, containsAll(['/pq', '/aac']));
          expect(requests.every((p) => p == '/pq' || p == '/aac'), isTrue);
        }
        await prepared.input.dispose();
        requests.clear();
        source.beginForegroundReopen();
        final again = await reopen();
        source.finishForegroundReopen();
        addTearDown(again.input.dispose);
        expect(requests, isNotEmpty);
        expect(requests.every((p) => p == '/pq' || p == '/aac'), isTrue);
        expect(refreshes, 2);
      },
    );
  }

  test(
    'probe to Swift handoff, typed failure, renewal and stale close',
    () async {
      final prepared = await prepare();
      final input = prepared.input;
      addTearDown(input.dispose);
      expect(input.channelArguments, {'manifestUrl': url});
      expect(reads, 4);
      final args = calls.single.arguments as Map;
      final id = args['id'];
      expect(args['video']['total'], video.bytes.length);
      expect(args['audio']['total'], audio.bytes.length);
      expect(args['video']['dts'], 0);
      expect(args['video']['count'], 2);
      expect(args['video']['last'], video.bytes.length - 1);
      expect(
        args['video']['original'],
        video.bytes.sublist(0, args['video']['indexOffset'] as int),
      );
      expect(
        args['video']['endpoints'].toString(),
        isNot(contains('forbidden-test')),
      );
      expect(
        (args['manifests'] as Map)['master.m3u8'],
        contains('VIDEO-RANGE=PQ'),
      );
      final renewed = await callback('renew', {'id': id, 'video': true});
      expect(renewed.toString(), contains('b.bilivideo.com/pq'));
      expect(renewed.toString(), isNot(contains('forbidden-test')));
      final failure = input.failures.first;
      await callback('failure', {
        'id': id,
        'kind': 'upstreamStatus',
        'status': 416,
      });
      expect((await failure).kind, DashFailureKind.upstreamStatus);
      await input.beforeSeek();
      await Future.wait([input.dispose(), input.dispose()]);
      expect(() => input.channelArguments, throwsStateError);
      expect(await callback('renew', {'id': id, 'video': true}), isNull);
      expect(calls.map((c) => c.method), ['open', 'seek', 'close']);
    },
  );

  test('untrusted local manifest is revoked exactly once', () async {
    url = 'http://127.0.0.1:1234/master.m3u8';
    await expectLater(prepare(), throwsArgumentError);
    expect(calls.map((c) => c.method), ['open', 'close']);
  });
  test('cancelled preparation creates no listener', () async {
    cancelled = true;
    await expectLater(prepare(), throwsA(isA<DashTransportException>()));
    expect(calls, isEmpty);
  });
}
