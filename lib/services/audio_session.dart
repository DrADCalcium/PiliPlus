import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/services/service_locator.dart';
import 'package:audio_session/audio_session.dart';

/// Interruption replies can arrive after a page change or a second interruption.
/// A video owner includes its session number. Audio pages register a bound
/// callback, so a replacement page cannot inherit the old one's resume.
final class AudioInterruptionState {
  Object? _paused;
  (Object, double)? _ducked;

  void rememberPause(Object? owner) => _paused = owner;

  bool takePause(Object? owner) {
    final previous = _paused;
    _paused = null;
    return previous != null && previous == owner;
  }

  double? duck(Object owner, double volume) {
    if (_ducked?.$1 == owner) return null;
    _ducked = (owner, volume);
    return volume * 0.5;
  }

  double? restore(Object? owner, double? volume) {
    final previous = _ducked;
    _ducked = null;
    if (previous == null ||
        previous.$1 != owner ||
        previous.$2 * 0.5 != volume) {
      return null;
    }
    return previous.$2;
  }
}

class AudioSessionHandler {
  final Future<AudioSession> _session = AudioSession.instance;
  final _interruption = AudioInterruptionState();

  Future<bool> setActive(bool active) async {
    return (await _session).setActive(active);
  }

  void cancelResume() => _interruption.rememberPause(null);

  AudioSessionHandler() {
    initSession();
  }

  Future<void> initSession() async {
    final session = await _session;
    session.configure(const AudioSessionConfiguration.music());

    session.interruptionEventStream.listen(_onInterrupted);

    // 耳机拔出暂停
    session.becomingNoisyEventStream.listen((_) {
      cancelResume();
      videoPlayerServiceHandler?.onPause?.call() ??
          PlPlayerController.pauseIfExists();
    });
  }

  void _onInterrupted(AudioInterruptionEvent event) {
    final player = PlPlayerController.instance;
    final video = player == null ? null : (player, player.playbackSessionId);
    final audio = videoPlayerServiceHandler;
    if (event.begin) {
      switch (event.type) {
        case .duck:
          if (player != null &&
              video != null &&
              player.playerStatus.isPlaying) {
            final target = _interruption.duck(video, player.volume.value);
            if (target != null) player.setVolume(target, showIndicator: false);
          }
        case .pause:
        case .unknown:
          cancelResume();
          final isAudioPlaying = audio?.isPlaying;
          if (isAudioPlaying != null) {
            if (isAudioPlaying()) {
              final resume = audio?.onPlay;
              audio?.onPause?.call();
              _interruption.rememberPause(resume);
            }
          } else if (player != null && player.playerStatus.isPlaying) {
            _interruption.rememberPause(video);
            player.pause(isInterrupt: true);
          }
      }
    } else {
      switch (event.type) {
        case .duck:
          final target = _interruption.restore(video, player?.volume.value);
          if (target != null) player?.setVolume(target, showIndicator: false);
        case .pause:
          final resume = audio?.onPlay;
          if (!_interruption.takePause(resume ?? video)) return;
          if (resume != null) {
            resume();
          } else {
            player?.resumeAfterInterruption();
          }
        case .unknown:
          cancelResume();
      }
    }
  }
}
