import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/ios_native/options.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/player_wire.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('old, duplicate and out-of-order events never advance the player', () {
    final wire = PlayerWire(10, 7, 2);
    final vectors = jsonDecode(
      File('test/fixtures/ios/player_wire.json').readAsStringSync(),
    ) as List;
    for (final vector in vectors.cast<Map>()) {
      expect(
        wire.accept({
          ...vector,
          'protocolVersion': 2,
          'session': 10,
          'sessionId': 7,
          'event': 'position',
        }),
        vector['accepted'],
      );
      if (vector['method'] == 'release') wire.command('release', {});
    }
    expect(() => wire.command('play', {}), throwsStateError);
  });

  test('a retry changes generation and a different owner changes page', () {
    final page = Object();
    final a = PlayerWire.forOwner(1, page);
    final b = PlayerWire.forOwner(2, page);
    final c = PlayerWire.forOwner(3, Object());
    expect(a.sessionId, b.sessionId);
    expect(b.generation, a.generation + 1);
    expect(c.sessionId, isNot(a.sessionId));
    expect(b.accept({...a.command('play', {}), 'event': 'ready'}), isFalse);
  });

  test('command acknowledgements must match the sending generation', () async {
    const channel = MethodChannel('test/player-wire');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var count = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'negotiate') {
        return {
          'protocolVersion': 2,
          'capabilities': ['avPlayer'],
        };
      }
      return {
        ...call.arguments as Map,
        'value': true,
        if (++count == 2) 'generation': 3,
      };
    });
    final wire = PlayerWire(9, 1, 1);
    await wire.negotiate(channel, 'avPlayer');
    await expectLater(wire.negotiate(channel, 'unknown'), throwsStateError);
    expect(await wire.send<bool>(channel, 'open', {}), isTrue);
    await expectLater(wire.send<bool>(channel, 'play', {}), throwsStateError);
  });

  test('all iOS sources use one system player and other platforms opt out', () {
    const on = IosPlayerOptions(avPlayerOnly: true);
    const off = IosPlayerOptions(avPlayerOnly: false);
    expect(on.stage, IosPlayerStage.avplayer);
    expect(on.includeLive && on.includeSdr && on.useSwiftDash, isTrue);
    expect(off.stage, IosPlayerStage.legacy);
    expect(off.enabled || off.nativeGeometry || off.useSwiftDash, isFalse);
  });
}
