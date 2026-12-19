import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/ios_native/mpv_player.dart';
import 'package:media_kit/media_kit.dart';

final class _PrerollFailure implements Exception {
  const _PrerollFailure(this.message);

  final String message;
}

/// 在外部确认轨道和视频输出就绪后，以静音暂停为起点推进 iOS 预播放。
///
/// 只通过 [NativePlayer.setProperty]/[NativePlayer.getProperty] 读写
/// pause/mute/time-pos，不调用 play()/pause()，
/// 不修改音量；[finish] 成功后由外部决定正常起播。
final class IosPreroll {
  IosPreroll(
    this._player, {
    required this.isCurrent,
    required this.start,
    required this.live,
    this.advanceLimit = maxAdvance,
  });

  static const maxAdvance = Duration(milliseconds: 1500);
  static const double _positionToleranceSeconds = 0.05;
  final NativePlayer _player;
  final bool Function() isCurrent;
  final Duration start;
  final bool live;
  final Duration advanceLimit;
  Timer? _deadline;
  bool _deadlineReached = false;
  double? _startTimePos;
  double? _stopTimePos;

  bool _started = false;
  bool? _wasMuted;
  Future<void>? _finishFuture;

  /// begin 已成功开始推进且尚未调用 finish。
  bool get started => _started;

  void _ensureCurrent() {
    if (_player.disposed) {
      throw const _PrerollFailure('播放器已释放，不能操作');
    }
    bool current;
    try {
      current = isCurrent();
    } on Object {
      current = false;
    }
    if (!current) {
      throw const _PrerollFailure('播放器已被替换，不能操作');
    }
  }

  bool _isUsable() {
    if (_player.disposed) return false;
    try {
      return isCurrent();
    } on Object {
      return false;
    }
  }

  void _forcePauseAndMute() {
    if (!_isUsable()) return;
    try {
      _player.setProperty('pause', 'yes');
    } on Object {
      // 尽力收尾，保留原始错误。
    }
    if (!_isUsable()) return;
    try {
      _player.setProperty('mute', 'yes');
    } on Object {
      // 尽力收尾，保留原始错误。
    }
  }

  String _read(String key, String failure) {
    _ensureCurrent();
    try {
      return _player.getProperty(key);
    } on Object {
      throw _PrerollFailure(failure);
    }
  }

  void _write(String key, String value, String failure) {
    _ensureCurrent();
    try {
      _player.setProperty(key, value);
    } on Object {
      throw _PrerollFailure(failure);
    }
  }

  static String _flag(String value) {
    final lower = value.trim().toLowerCase();
    return lower == 'yes' || lower == 'no' ? lower : '未知';
  }

  static double? _parseTimePos(String value) {
    final text = value.trim();
    if (text.length > 20 || !RegExp(r'^\d+(?:\.\d+)?$').hasMatch(text)) {
      return null;
    }
    final number = double.tryParse(text);
    if (number == null || !number.isFinite) return null;
    return number;
  }

  double? _samplePosition() {
    _ensureCurrent();
    try {
      return _parseTimePos(_player.getProperty('time-pos'));
    } on Object {
      return null;
    }
  }

  bool _canSkipSeek() {
    if (live) return false;
    final begin = _startTimePos;
    final stop = _stopTimePos;
    if (begin == null || stop == null) return false;
    final target = start.inMicroseconds / Duration.microsecondsPerSecond;
    bool near(double a, double b) => (a - b).abs() <= _positionToleranceSeconds;
    // 暂停命令生效前可能还有最后一帧推进，尤其是独立定时器先触发时。
    final paused = _samplePosition();
    return paused != null &&
        near(begin, stop) &&
        near(begin, target) &&
        near(stop, target) &&
        near(paused, target) &&
        near(paused, begin);
  }

  /// 仅在外部确认轨道和视频输出就绪后调用。
  Future<void> begin() {
    if (_started) return Future<void>.value();
    if (_finishFuture != null) {
      return Future<void>.error(StateError('预播放流程已结束'));
    }
    if (_player case final IosMpvPlayer player) return _beginNative(player);
    return Future<void>.sync(_begin);
  }

  Future<void> _beginNative(IosMpvPlayer player) async {
    _ensureCurrent();
    await player.refresh();
    _ensureCurrent();
    final mute = player.getProperty('mute');
    if (mute != 'yes' && mute != 'no') throw StateError('静音状态未知');
    _wasMuted = mute == 'yes';
    _startTimePos = _samplePosition();
    try {
      await player.preroll(start: true);
      _ensureCurrent();
      _started = true;
      _deadline = Timer(advanceLimit, () {
        if (!_started || !_isUsable()) return;
        _deadlineReached = true;
        _stopTimePos = _samplePosition();
        _forcePauseAndMute();
      });
    } on Object {
      _forcePauseAndMute();
      rethrow;
    }
  }

  void _begin() {
    try {
      _ensureCurrent();

      var pause = _flag(_read('pause', '无法读取暂停状态'));
      if (pause != 'yes') {
        _write('pause', 'yes', '无法暂停播放器');
        pause = _flag(_read('pause', '无法确认暂停状态'));
        if (pause != 'yes') {
          throw const _PrerollFailure('无法确认暂停状态，未开始播放');
        }
      }

      final originalMute = _flag(_read('mute', '无法读取静音状态'));
      if (originalMute != 'yes' && originalMute != 'no') {
        throw const _PrerollFailure('无法确认当前静音状态，未开始播放');
      }
      _wasMuted = originalMute == 'yes';

      _write('mute', 'yes', '无法设置静音');
      if (_flag(_read('mute', '无法确认静音状态')) != 'yes') {
        throw const _PrerollFailure('无法确认静音，未开始播放');
      }

      _startTimePos = _samplePosition();

      _write('pause', 'no', '无法开始播放');
      if (_flag(_read('pause', '无法确认暂停状态')) != 'no') {
        throw const _PrerollFailure('无法确认开始推进，已保持暂停');
      }
      _started = true;
      // A platform channel query can outlive the entire probe window.
      // Stop independently, leaving seek/unmute to the normal finish path.
      _deadline = Timer(advanceLimit, () {
        if (!_started || !_isUsable()) return;
        _deadlineReached = true;
        try {
          _stopTimePos = _samplePosition();
        } on _PrerollFailure {
          // The player was replaced during the sample.
        } finally {
          _forcePauseAndMute();
        }
      });
    } on _PrerollFailure catch (error) {
      _forcePauseAndMute();

      throw StateError(error.message);
    } on Object {
      _forcePauseAndMute();
      const message = '开始预播放失败，已保持静音暂停';

      throw StateError(message);
    }
  }

  /// 重复调用保持幂等；失败或 restore=false 时保持静音暂停等待释放。
  Future<void> finish({required bool restore}) {
    return _finishFuture ??= _finish(restore);
  }

  Future<void> _finish(bool restore) async {
    if (!_started) return;
    _started = false;
    _deadline?.cancel();
    try {
      if (!_deadlineReached) _stopTimePos = _samplePosition();
      if (_player case final IosMpvPlayer player) {
        await player.preroll(start: false, mute: true);
        _ensureCurrent();
        if (restore) {
          if (!live && !_canSkipSeek()) {
            await player.seek(start).timeout(const Duration(seconds: 2));
            _ensureCurrent();
          }
          await player.preroll(start: false, mute: _wasMuted!);
        }
        return;
      }
      _write('pause', 'yes', '无法强制暂停');
      if (_flag(_read('pause', '无法确认暂停状态')) != 'yes') {
        throw const _PrerollFailure('无法确认暂停状态，保持静音暂停');
      }

      if (!restore) return;

      final wasMuted = _wasMuted;
      if (wasMuted == null) {
        throw const _PrerollFailure('缺少原始静音状态，保持静音暂停');
      }

      if (!live && !_canSkipSeek()) {
        _ensureCurrent();
        try {
          await _player.seek(start).timeout(const Duration(seconds: 2));
        } on Object {
          throw const _PrerollFailure('定位原起点失败，保持静音暂停');
        }
        _ensureCurrent();
      }

      if (_flag(_read('pause', '无法确认定位后的暂停状态')) != 'yes') {
        throw const _PrerollFailure('定位后未保持暂停');
      }
      final targetMute = wasMuted ? 'yes' : 'no';
      _write('mute', targetMute, '无法恢复原静音状态');
      if (_flag(_read('mute', '无法确认静音状态')) != targetMute) {
        throw const _PrerollFailure('无法确认原静音状态，保持静音暂停');
      }
    } on _PrerollFailure catch (error) {
      _forcePauseAndMute();

      throw StateError(error.message);
    } on Object {
      _forcePauseAndMute();
      const message = '结束预播放失败，保持静音暂停';

      throw StateError(message);
    }
  }
}
