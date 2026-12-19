import 'dart:async';
import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/output/dash/dash_system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:flutter/services.dart';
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
  final video = RangeFixture('pq');
  final audio = RangeFixture('aac');
  late HttpServer server;
  late int reads;
  late List<MethodCall> calls;
  String? url;
  late bool cancelled;

  setUp(() async {
    reads = 0;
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
        final source = request.uri.path == '/pq' ? video : audio;
        final bounds = request.headers
            .value('range')!
            .substring(6)
            .split('-')
            .map(int.parse)
            .toList();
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

  Future<DashSystemPrepareResult> prepare() {
    final real = _LocalClient().createHttpClient(null)
      ..findProxy = (_) => 'DIRECT';
    addTearDown(() => real.close(force: true));
    return HttpOverrides.runZoned(
      () => prepareDashSystemInput(
        videoUris: [Uri.https('a.bilivideo.com', 'pq')],
        audioUris: [Uri.https('a.bilivideo.com', 'aac')],
        videoInitialization: video.initialization,
        videoIndexRange: video.indexRange,
        audioInitialization: audio.initialization,
        audioIndexRange: audio.indexRange,
        videoBandwidth: 24000,
        audioBandwidth: 32000,
        frameRate: 25,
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
