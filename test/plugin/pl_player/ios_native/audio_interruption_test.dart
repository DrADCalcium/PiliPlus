import 'package:PiliPlus/services/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AudioInterruptionState state;
  setUp(() => state = AudioInterruptionState());

  test(
    'interruption only resumes the paused video session or audio owner once',
    () {
      final video = Object();
      final audio = Object();
      state.rememberPause((video, 7));
      expect(state.takePause((video, 8)), isFalse);
      expect(state.takePause((video, 7)), isFalse);
      state.rememberPause((video, 8));
      expect(state.takePause((video, 8)), isTrue);
      expect(state.takePause((video, 8)), isFalse);
      state.rememberPause(audio);
      expect(state.takePause(Object()), isFalse);
      state.rememberPause(audio);
      expect(state.takePause((video, 8)), isFalse);
    },
  );

  test('noisy, unknown or explicit pause invalidates an older resume', () {
    final audio = Object();
    state
      ..rememberPause(audio)
      ..rememberPause(null);
    expect(state.takePause(audio), isFalse);
    expect(state.takePause(null), isFalse);
  });

  test('duck only restores an unchanged volume for the original owner', () {
    final owner = Object();
    expect(state.restore(owner, 0.4), isNull);
    expect(state.duck(owner, 0.8), 0.4);
    expect(state.duck(owner, 0.4), isNull);
    expect(state.restore(owner, 0.4), 0.8);
    state.duck(owner, 0.8);
    expect(state.restore(owner, 0.3), isNull);
    state.duck(owner, 0.8);
    expect(state.restore(Object(), 0.4), isNull);
  });
}
