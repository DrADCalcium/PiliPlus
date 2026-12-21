import 'dart:convert';

import 'package:PiliPlus/models/common/audio_normalization.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/backend_feature_bounds.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/mpv_player.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/sdr_output.dart';
import 'package:PiliPlus/plugin/pl_player/models/video_fit_type.dart';
import 'package:PiliPlus/plugin/pl_player/output/ios_preroll.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _Gain with AudioNormalizationMixin {}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('piliplus/native-mpv');
  final owner = Object();
  final commands = <Map>[];
  final props = <String, String>{};
  late IosMpvPlayer player;
  late int eventId;
  late Map first;
  Future<IosMpvPlayer> create() => IosMpvPlayer.create(
    owner: owner,
    configuration: const PlayerConfiguration(vo: 'libmpv'),
  );

  Future<void> emit(
    String name, {
    Map<String, String>? changes,
    int source = 1,
    int seek = 0,
    Map? session,
  }) async {
    final packet = {
      ...(session ?? first),
      'event': name,
      'properties': ?changes,
      'source': source,
      'seek': seek,
      'seq': ++eventId,
    };
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall('event', packet)),
      (_) {},
    );
  }

  setUp(() async {
    eventId = 0;
    commands.clear();
    props
      ..clear()
      ..addAll({
        'pause': 'yes',
        'mute': 'no',
        'time-pos': '0',
        'has-alimiter': 'yes',
      });
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'negotiate') {
        return {
          'protocolVersion': 2,
          'capabilities': ['mpv'],
        };
      }
      final raw = call.arguments as Map;
      commands.add(raw);
      final args = raw['args'] as Map;
      Object value = true;
      switch (raw['method']) {
        case 'open':
        case 'snapshot':
          value = props;
        case 'set':
          value = props[args['key']] = args['value'];
        case 'preroll':
          props['pause'] = args['start'] ? 'no' : 'yes';
          props['mute'] = args['start'] || args['mute'] == true ? 'yes' : 'no';
          value = props;
      }
      return {...raw, 'value': value};
    });
    player = await create();
    first = commands.first;
  });
  tearDown(() async {
    await player.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'Listening keeps its own session and never builds a video host',
    () async {
      final audio = await IosMpvPlayer.audio(
        owner: Object(),
        options: {'vo': 'libmpv', 'vid': 'auto', 'cache-secs': '12'},
      );
      try {
        final packet = commands.last;
        expect(audio.handle, isNot(player.handle));
        expect(audio.headless, isTrue);
        expect(player.headless, isFalse);
        expect(packet['args']['options'], containsPair('vo', 'null'));
        expect(packet['args']['options'], containsPair('vid', 'no'));
        expect(packet['args']['options'], containsPair('cache-secs', '12'));
        final host = IosSdrOutput(audio);
        expect(host.buildView(), isA<SizedBox>());
        await audio.open(const Media('audio'), play: false);
        await emit(
          'snapshot',
          session: packet,
          changes: {
            'playing': 'yes',
            'audio-params': '{"samplerate":48000}',
            'time-pos': '0.8',
          },
        );
        expect(audio.state.audioParams.sampleRate, 48000);
        expect(audio.state.position.inMilliseconds, 800);
        expect(player.state.position, Duration.zero);
        expect(host.id.value, isNull);
      } finally {
        await audio.dispose();
      }
      expect(player.disposed, isFalse);
    },
  );

  test(
    'iOS minimal avfilter preserves 100–300% without unsupported commands',
    () async {
      props['has-alimiter'] = 'no';
      final audio = await create();
      try {
        final gain = _Gain();
        for (final percent in [125, 300, 100]) {
          await gain.setVolumeCapped(audio, percent / 100);
          expect(audio.state.volume, percent);
          expect(audio.getProperty('af'), isEmpty);
        }
        expect(commands.any((cmd) => cmd['args']['key'] == 'af'), isFalse);
        await expectLater(audio.applyGain(3.1, null), throwsRangeError);
      } finally {
        await audio.dispose();
      }
    },
  );

  test(
    'limiter is acknowledged once per player and removed before returning to 100%',
    () async {
      final gain = _Gain();
      final next = await create();
      try {
        await gain.setVolumeCapped(player, 1.5);
        await gain.setVolumeCapped(player, 1.5);
        await gain.setVolumeCapped(next, 1.5);
        expect(player.getProperty('af'), startsWith('alimiter=level_in='));
        expect(next.getProperty('af'), player.getProperty('af'));
        expect(next.state.volume, 100);
        await gain.setVolumeCapped(next, 1);
        expect(next.getProperty('af'), isEmpty);
        expect(player.getProperty('af'), contains('level=0'));
        final filters = commands.where(
          (command) => command['args']['key'] == 'af',
        );
        expect(filters, hasLength(3));
      } finally {
        await next.dispose();
      }
    },
  );

  test(
    'session events map actual track and geometry, use no texture',
    () async {
      final output = IosSdrOutput(player);
      await player.open(const Media('first'), play: false);
      await emit(
        'snapshot',
        changes: {
          'playing': 'yes',
          'duration': '20.5',
          'time-pos': '1.500',
          'demuxer-cache-time': '3.1',
          'video-out-params': jsonEncode({
            'dw': 160,
            'dh': 96,
            'gamma': 'pq',
            'primaries': 'bt.2020',
          }),
          'audio-params': jsonEncode({'samplerate': 48000, 'channel-count': 2}),
          'track-list': jsonEncode([
            {'type': 'audio', 'id': 2, 'selected': true, 'codec': 'aac'},
          ]),
          'sub-text': ' 字幕 ',
        },
      );
      await emit('rendered');
      await output.waitUntilFirstFrameRendered;
      expect(output.id.value, isNull);
      expect(player.handle, isNegative);
      expect(player.state.width, 160);
      expect(player.state.height, 96);
      expect(player.state.videoParams.gamma, 'pq');
      expect(player.state.audioParams.sampleRate, 48000);
      expect(player.state.track.audio.id, '2');
      expect(player.state.subtitle.first, '字幕');
      expect(player.state.position.inMilliseconds, 1500);
      expect(player.state.duration.inMilliseconds, 20500);
      expect(player.state.buffer.inMilliseconds, 3100);
      expect(player.state.playing, isTrue);
    },
  );

  test('stale events cannot update a new source or owner generation', () async {
    await player.open(const Media('first'));
    await player.open(const Media('second'));
    await emit('snapshot', changes: {'time-pos': '8', 'playing': 'yes'});
    await emit('completed');
    await emit('error');
    expect(player.state.position, Duration.zero);
    expect(player.state.playing, isFalse);
    expect(player.state.completed, isFalse);
    await player.seek(const Duration(seconds: 2));
    await emit('snapshot', changes: {'time-pos': '55'}, source: 2);
    expect(player.state.position.inSeconds, 2);
    final completions = <bool>[];
    final sub = player.stream.completed.listen(completions.add);
    await emit('completed', source: 2);
    await emit('completed', source: 2, seek: 1);
    await emit('completed', source: 2, seek: 1);
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(completions, [true]);
    await Future.wait([player.dispose(), player.dispose()]);
    expect(commands.where((c) => c['method'] == 'release'), hasLength(1));
    player = await create();
    expect(commands.last['sessionId'], first['sessionId']);
    expect(
      commands.last['generation'],
      greaterThan(first['generation'] as int),
    );
    await emit('snapshot', changes: {'time-pos': '35'});
    expect(player.state.position, Duration.zero);
  });

  test(
    'native preroll restores initial mute, cancellation holds pause',
    () async {
      await player.open(const Media('first'), play: false);
      for (final restore in [true, false]) {
        final preroll = IosPreroll(
          player,
          isCurrent: () => true,
          start: Duration.zero,
          live: false,
        );
        await preroll.begin();
        expect(props['mute'], 'yes');
        expect(props['pause'], 'no');
        await preroll.finish(restore: restore);
        expect(props['mute'], restore ? 'no' : 'yes');
        expect(props['pause'], 'yes');
      }
    },
  );

  test('native geometry retains nine fits without disabling legacy bounds', () {
    for (final backend in [
      PlaybackBackend.iosMpvEdr,
      PlaybackBackend.iosMpvSdr,
      PlaybackBackend.avPlayerFormal,
    ]) {
      final native = BackendFeatureBounds.resolve(
        backend: backend,
        nativeGeometry: true,
      );
      expect(native.supportedFits, VideoFitType.values.toSet());
      expect(
        native.supportsZoomPan &&
            native.supportsRotation &&
            native.supportsFlip,
        isTrue,
      );
    }
    expect(
      BackendFeatureBounds.resolve(backend: PlaybackBackend.avPlayerFormal)
          .supportedFits,
      hasLength(3),
    );
  });
}
