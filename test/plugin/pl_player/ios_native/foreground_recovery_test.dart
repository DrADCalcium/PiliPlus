import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/ios_native/foreground_recovery.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

IosPlaybackHealth _state({
  int seconds = 23,
  bool playing = false,
  bool waiting = false,
  bool ready = true,
  bool failed = false,
}) => (
  position: Duration(seconds: seconds),
  playing: playing,
  waiting: waiting,
  ready: ready,
  failed: failed,
);

void main() {
  late IosForegroundRecovery trip;
  late IosPlaybackHealth engine;
  late List<String> calls;
  late bool current;
  setUp(() {
    calls = [];
    current = true;
    engine = _state();
    trip = IosForegroundRecovery(
      session: 7,
      position: engine.position,
      wantsPlay: true,
    )..leave(hidden: true);
  });

  Future<IosReturnAction> resume({
    Future<bool> Function()? focus,
    Future<IosPlaybackHealth> Function()? read,
  }) => trip.resume(
    current: () => current,
    read: () async {
      calls.add('read');
      return read == null ? engine : await read();
    },
    activate: () async {
      calls.add('focus');
      return focus == null || await focus();
    },
    play: () async {
      calls.add('play');
    },
  );

  testWidgets('original play intent survives a late pause notification', (
    tester,
  ) async {
    final result = resume();
    await tester.pump();
    expect(calls, ['read', 'focus', 'play']);
    engine = _state(seconds: 24, playing: true);
    await tester.pump(const Duration(seconds: 3));
    expect(await result, IosReturnAction.healthy);
    expect(trip.position.inSeconds, 24);
    expect(calls.where((e) => e == 'play'), hasLength(1));
  });

  test(
    'manual pause and denied focus never trigger automatic playback',
    () async {
      trip.wantsPlay = false;
      expect(await resume(), IosReturnAction.healthy);
      expect(calls, ['read']);
      trip.wantsPlay = true;
      expect(await resume(focus: () async => false), IosReturnAction.healthy);
      expect(trip.wantsPlay, isFalse);
      expect(calls, ['read', 'read', 'focus']);
    },
  );

  test(
    'background failure keeps the last good position without requesting audio',
    () async {
      trip
        ..wantsPlay = false
        ..remember(const Duration(seconds: 30))
        ..remember(Duration.zero)
        ..fail()
        ..remember(const Duration(seconds: 1));
      expect(await resume(), IosReturnAction.reopen);
      expect(trip.position.inSeconds, 30);
      expect(trip.wantsPlay, isFalse);
      expect(calls, isEmpty);
    },
  );

  test('failed or missing native item is never sent a play command', () async {
    engine = _state(failed: true, seconds: 0);
    expect(await resume(), IosReturnAction.reopen);
    expect(trip.position.inSeconds, 23);
    expect(
      await resume(read: () async => throw TimeoutException('missing')),
      IosReturnAction.reopen,
    );
    expect(calls, ['read', 'focus', 'read', 'focus']);
  });

  testWidgets('waiting is not playback and buffering gets a second chance', (
    tester,
  ) async {
    engine = _state(waiting: true);
    final result = resume();
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(calls, ['read', 'focus', 'read']);
    engine = _state(playing: true, seconds: 25);
    await tester.pump(const Duration(seconds: 5));
    expect(await result, IosReturnAction.healthy);
    expect(calls, isNot(contains('play')));
  });

  testWidgets('stuck waiting reopens after eight seconds without a play loop', (
    tester,
  ) async {
    engine = _state(waiting: true);
    final result = resume();
    await tester.pump();
    await tester.pump(const Duration(seconds: 8));
    expect(await result, IosReturnAction.reopen);
    expect(calls, ['read', 'focus', 'read', 'read']);
  });

  testWidgets('nonzero requested rate with a stopped clock needs a new item', (
    tester,
  ) async {
    engine = _state(playing: true);
    final result = resume();
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(await result, IosReturnAction.reopen);
    expect(calls, isNot(contains('play')));
  });

  testWidgets(
    'audio progress with a missing display layer preserves the newest position',
    (tester) async {
      engine = _state(playing: true, ready: false);
      final result = resume();
      await tester.pump();
      engine = _state(playing: true, ready: false, seconds: 26);
      await tester.pump(const Duration(seconds: 3));
      expect(await result, IosReturnAction.reopen);
      expect(trip.position.inSeconds, 26);
    },
  );

  testWidgets('paused layer can reattach without playing or reopening', (
    tester,
  ) async {
    trip.wantsPlay = false;
    engine = _state(ready: false);
    final result = resume();
    await tester.pump();
    engine = _state();
    await tester.pump(const Duration(seconds: 3));
    expect(await result, IosReturnAction.healthy);
    expect(calls, ['read', 'read']);
  });

  testWidgets('an async item failure wakes the check immediately', (
    tester,
  ) async {
    final result = resume();
    await tester.pump();
    trip.fail();
    await tester.pump();
    expect(await result, IosReturnAction.reopen);
    expect(calls, ['read', 'focus', 'play']);
  });

  testWidgets('a second lock cancels the first check and keeps its failure', (
    tester,
  ) async {
    final result = resume();
    await tester.pump();
    trip
      ..leave(hidden: false)
      ..leave(hidden: true)
      ..fail();
    await tester.pump();
    expect(await result, IosReturnAction.cancelled);
    expect(await resume(), IosReturnAction.reopen);
    expect(calls, ['read', 'focus', 'play', 'focus']);
  });

  test('route replacement or PiP during focus prevents a stale play', () async {
    expect(
      await resume(
        focus: () async {
          current = false;
          return true;
        },
      ),
      IosReturnAction.cancelled,
    );
    trip.fail();
    expect(await resume(), IosReturnAction.cancelled);
    expect(calls, ['read', 'focus']);
  });

  test(
    'a denied audio session also prevents autoplay on a replacement',
    () async {
      trip.fail();
      expect(
        await resume(focus: () async => throw StateError('interruption')),
        IosReturnAction.reopen,
      );
      expect(trip.wantsPlay, isFalse);
      expect(calls, ['focus']);
    },
  );

  testWidgets('an audio interruption cancels the pending automatic start', (
    tester,
  ) async {
    final permission = Completer<bool>();
    final result = resume(focus: () => permission.future);
    await tester.pump();
    trip
      ..invalidate()
      ..wantsPlay = false;
    permission.complete(true);
    await tester.pump();
    expect(await result, IosReturnAction.cancelled);
    expect(await resume(), IosReturnAction.healthy);
    expect(calls, ['read', 'focus', 'read']);
  });

  testWidgets(
    'stale playing event cannot override a paused foreground intent',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('piliplus/avplayer');
      final input = LocalSystemInput.tryCreate('test/fixtures/ios/sdr.mp4')!;
      final session = SystemPlayerSession.create(input, Object());
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'release') return null;
        expect(call.method, 'playbackHealth');
        expect((call.arguments as Map)['session'], session.id);
        return {
          'ready': true,
          'layerReady': true,
          'position': 1024,
          'playing': false,
          'waiting': false,
          'failed': false,
        };
      });
      try {
        session.state.playing = true;
        trip.wantsPlay = false;
        expect(
          await resume(read: session.playbackHealth),
          IosReturnAction.healthy,
        );
        expect(trip.position.inMilliseconds, 1024);
        expect(calls, ['read']);
        session.state.error = 'transport closed';
        expect(
          await resume(read: session.playbackHealth),
          IosReturnAction.reopen,
        );
        await session.release();
        expect((await session.playbackHealth()).failed, isTrue);
      } finally {
        await session.release();
        messenger.setMockMethodCallHandler(channel, null);
      }
    },
  );

  test('failed PiP request returns a deferred failure exactly once', () async {
    trip
      ..fail()
      ..waitForPip();
    expect(trip.takePipFallback(), isTrue);
    expect(trip.takePipFallback(), isFalse);
    expect(await resume(), IosReturnAction.reopen);
    expect(calls, ['focus']);
  });

  test('an active PiP handoff or second lock retires the pending fallback', () {
    trip
      ..waitForPip()
      ..invalidate();
    expect(trip.takePipFallback(), isFalse);
    trip
      ..waitForPip()
      ..leave(hidden: true);
    expect(trip.takePipFallback(), isFalse);
  });

  test(
    'completion before the first native reply preempts a new start',
    () async {
      final receipt = Completer<IosPlaybackHealth>();
      final result = resume(read: () => receipt.future);
      trip.invalidate();
      receipt.complete(engine);
      expect(await result, IosReturnAction.cancelled);
      expect(calls, ['read']);
    },
  );

  testWidgets(
    'late segment failure after buffered progress keeps the same track eligible',
    (tester) async {
      engine = _state(playing: true);
      final result = resume();
      await tester.pump();
      engine = _state(playing: true, seconds: 26);
      await tester.pump(const Duration(seconds: 3));
      expect(await result, IosReturnAction.healthy);
      final late = trip.waitForPendingRequests();
      expect(trip.checkingPlayback, isFalse);
      await tester.pump(const Duration(seconds: 5));
      trip
        ..remember(const Duration(seconds: 31))
        ..fail();
      await tester.pump();
      expect(await late, IosReturnAction.reopen);
      expect(trip.position.inSeconds, 31);
      expect(calls, ['read', 'focus', 'read']);
    },
  );

  testWidgets(
    'passive network observation expires or cancels without polling',
    (tester) async {
      final expired = trip.waitForPendingRequests();
      await tester.pump(const Duration(seconds: 12));
      expect(await expired, IosReturnAction.healthy);
      final pending = trip.waitForPendingRequests();
      trip.invalidate();
      await tester.pump();
      expect(await pending, IosReturnAction.cancelled);
      expect(calls, isEmpty);
    },
  );

  test('manual command invalidates an in-flight native reply', () async {
    final result = resume(
      read: () async {
        trip.invalidate();
        return engine;
      },
    );
    expect(await result, IosReturnAction.cancelled);
    expect(calls, ['read']);
  });
}
