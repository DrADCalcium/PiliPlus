import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  test(
    'direct media keeps signed bytes private and separate from a lease',
    () async {
      const signed =
          'https://upos-sz.bilivideo.com:443/a.mp4?sign=private%2f%2B&x=1&x=2';
      final video = DirectSystemInput(source: signed, local: false);
      expect(video.channelArguments, {'directUrl': signed});
      expect(video.label, isNot(contains('private')));
      expect(video.toString(), isNot(contains('private')));
      expect(video.isLocalVerification, isFalse);
      expect(video.audioOnly, isFalse);
      expect(video.live, isFalse);
      await video.dispose();
      await video.dispose();
      expect(() => video.channelArguments, throwsStateError);

      const audio = 'https://cdn.example.org/audio.m4s';
      expect(
        DirectSystemInput(
          source: audio,
          local: false,
          audioOnly: true,
        ).channelArguments,
        {'directUrl': audio, 'audioOnly': true},
      );
      const live = 'https://live.example.org:8443/T.M3U8?sign=signed';
      expect(
        DirectSystemInput(
          source: live,
          local: false,
          live: true,
        ).channelArguments,
        {'directUrl': live, 'live': true},
      );
    },
  );

  test('rejects unsafe or malformed addresses without exposing the source', () {
    for (final source in [
      '',
      'file:///private/v.mp4',
      'data:audio/mpeg,private',
      'http://cdn.bilivideo.com/private',
      'https://user:private@cdn.example.org/v',
      'https://@cdn.example.org/private',
      'https://cdn.example.org/v.mp4?%53ESSDATA=private',
      'https://cdn.example.org/v.mp4?sign=x&access_key=private',
      'https://cdn.example.org/v#private',
      'https://cdn.example.org:0/private',
      'https://cdn.example.org:65536/private',
      'https://cdn.example.org:/private',
      'https://cdn.example.org/private%zz',
      'https://cdn.example.org/private\r\nCookie:x',
      r'https://cdn.example.org\@private.test/v',
      'https://cdn.example.org/?private',
      'https://localhost/private',
      'https://a.localhost/private',
      'https://127.0.0.1:4422/private',
      'https://[::1]/private',
      'https://2130706433/private',
      'https://%31%32%37.0.0.1/private',
      'http://127.0.0.1:9999/SECRET/master.m3u8',
    ]) {
      expect(
        () => DirectSystemInput(source: source, local: false),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.toString(),
            'message',
            isNot(contains('private')),
          ),
        ),
      );
    }
    expect(
      () => DirectSystemInput(
        source: 'https://cdn.example.org/v.flv?key=.m3u8',
        local: false,
        live: true,
      ),
      throwsArgumentError,
    );
  });

  test(
    'formal local files use a different key from a verification sample',
    () async {
      final path = File('test/fixtures/ios/sdr.mp4').absolute.path;
      final sample = LocalSystemInput.tryCreate(path)!;
      expect(sample.channelArguments, {'path': path});
      expect(sample.isLocalVerification, isTrue);
      final video = DirectSystemInput(source: path, local: true);
      expect(video.channelArguments, {'directPath': path});
      expect(video.isLocalVerification, isFalse);
      expect(video.label, isNot(contains(path)));
      final dir = Directory.systemTemp.createTempSync('av-direct-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final audio = File('test/fixtures/ios/aac.mp4')
          .copySync('${dir.path}/audio.m4s')
          .path;
      expect(
        DirectSystemInput(
          source: audio,
          local: true,
          audioOnly: true,
        ).channelArguments,
        {'directPath': audio, 'audioOnly': true},
      );
      for (final invalid in [
        audio,
        'test/fixtures/ios/sdr.mp4',
        Uri.file(path).toString(),
        'https://cdn.example.com/v.mp4',
        '${dir.path}/missing.mp4',
        (Directory('${dir.path}/folder.mp4')..createSync()).path,
        (File('${dir.path}/empty.mp4')..createSync()).path,
      ]) {
        expect(
          () => DirectSystemInput(source: invalid, local: true),
          throwsArgumentError,
        );
      }
      expect(
        () => DirectSystemInput(source: path, local: true, live: true),
        throwsArgumentError,
      );
      await sample.dispose();
      await video.dispose();
    },
  );

  test(
    'audio-only leases retain ownership checks and never enable capture',
    () async {
      final transport = DashTransport(
        videoUris: [Uri.https('example.org', '/video')],
        audioUris: [Uri.https('example.org', '/audio')],
      );
      addTearDown(transport.close);
      final uri = await transport.serve({
        'master.m3u8': DashResource.bytes([1]),
      });
      expect(
        () => DirectSystemInput(source: uri.toString(), local: false),
        throwsArgumentError,
      );
      expect(
        () => RegisteredManifestSystemInput(
          transport: transport,
          manifestUri: uri.replace(
            port: uri.port == 65535 ? 65534 : uri.port + 1,
          ),
          audioOnly: true,
        ),
        throwsArgumentError,
      );
      final input = RegisteredManifestSystemInput(
        transport: transport,
        manifestUri: uri,
        isLocalVerification: false,
        audioOnly: true,
        frameRate: 25,
        video: await RangeFixture('avc').inspect(),
        audio: await RangeFixture('aac').inspect(),
      );
      expect(input.channelArguments, {
        'manifestUrl': uri.toString(),
        'audioOnly': true,
      });
      expect(input.sdrCaptureRate, isNull);
      await input.dispose();
      expect(() => input.channelArguments, throwsStateError);
    },
  );
}
