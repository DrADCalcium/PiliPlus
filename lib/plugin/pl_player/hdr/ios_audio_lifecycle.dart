import 'dart:async';
import 'dart:io' show Platform;

import 'package:audio_session/audio_session.dart';

/// 音频中断类型，对应现有 `audio_session` 的中断事件。
enum IosAudioInterruptionType { pause, duck, unknown }

/// 一次音频中断的开始或结束。
///
/// [shouldResume] 只在结束事件上可能为 true，表示系统允许恢复之前被中断的
/// 播放。本类只转发事件，不暂停、不恢复，也不修改音量或用户偏好。
final class IosAudioInterruptionEvent {
  const IosAudioInterruptionEvent({
    required this.begin,
    required this.type,
    required this.shouldResume,
    required this.observedAt,
  });

  final bool begin;
  final IosAudioInterruptionType type;
  final bool shouldResume;
  final DateTime observedAt;

  @override
  String toString() =>
      'IosAudioInterruptionEvent(${begin ? "begin" : "end"}, '
      '${type.name}, shouldResume=$shouldResume)';
}

/// 音频输出路由变化原因，保留系统给出的完整原因集合。
enum IosAudioRouteChangeReason {
  unknown,
  newDeviceAvailable,
  oldDeviceUnavailable,
  categoryChange,
  override,
  wakeFromSleep,
  noSuitableRouteForCategory,
  routeConfigurationChange,
}

/// 一次音频路由变化。`noisy` 对应旧设备（例如耳机）刚被移除。
final class IosAudioRouteChangeEvent {
  const IosAudioRouteChangeEvent({
    required this.reason,
    required this.noisy,
    required this.observedAt,
  });

  final IosAudioRouteChangeReason reason;
  final bool noisy;
  final DateTime observedAt;

  @override
  String toString() =>
      'IosAudioRouteChangeEvent(${reason.name}, noisy=$noisy)';
}

/// 被动监听 iOS 音频中断与路由变化，供后续音频/画中画协调逻辑使用。
///
/// 直接复用 `audio_session` 已经建立的系统通知转发（现有
/// `AudioSessionHandler` 也监听同一组广播流），不新增原生 AVAudioSession
/// 观察者，不调用 `configure`/`setActive`，不占用或重配音频会话。
/// 现有 `AudioSessionHandler` 仍负责实际暂停、恢复与拔耳机暂停，因此调用方
/// 不要重复执行这些播放控制。
final class IosAudioLifecycleMonitor {
  final _interruptions =
      StreamController<IosAudioInterruptionEvent>.broadcast();
  final _routeChanges = StreamController<IosAudioRouteChangeEvent>.broadcast();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Future<void>? _starting;
  bool _started = false;
  bool _disposed = false;

  /// 音频中断开始/结束事件。重复调用 [start] 不会重复订阅。
  Stream<IosAudioInterruptionEvent> get interruptions => _interruptions.stream;

  /// 音频路由变化事件。重复调用 [start] 不会重复订阅。
  Stream<IosAudioRouteChangeEvent> get routeChanges => _routeChanges.stream;

  /// 开始被动监听。非 iOS 或插件不可用时保持空流，不抛出、不接管音频会话。
  Future<void> start() {
    if (_disposed || _started) return Future<void>.value();
    return _starting ??= _start();
  }

  Future<void> _start() async {
    if (!Platform.isIOS) {
      _started = true;
      return;
    }
    try {
      final session = await AudioSession.instance;
      if (_disposed) return;
      final avSession = AVAudioSession();
      _subscriptions.add(
        session.interruptionEventStream.listen(
          _onInterruption,
          onError: (Object _) {},
        ),
      );
      _subscriptions.add(
        avSession.routeChangeStream.listen(
          _onRouteChange,
          onError: (Object _) {},
        ),
      );
      _started = true;
    } on Object {
      // 插件未注册或非 iOS 环境保持空流，不使用其他通道抢占音频会话。
    }
  }

  void _onInterruption(AudioInterruptionEvent event) {
    if (_disposed) return;
    final ended = !event.begin;
    _interruptions.add(
      IosAudioInterruptionEvent(
        begin: event.begin,
        type: switch (event.type) {
          AudioInterruptionType.pause => IosAudioInterruptionType.pause,
          AudioInterruptionType.duck => IosAudioInterruptionType.duck,
          AudioInterruptionType.unknown => IosAudioInterruptionType.unknown,
        },
        // audio_session 把带 shouldResume 选项的结束事件映射为 pause；
        // 其它结束原因不表示系统允许自动恢复。
        shouldResume: ended && event.type == AudioInterruptionType.pause,
        observedAt: DateTime.now(),
      ),
    );
  }

  void _onRouteChange(AVAudioSessionRouteChange change) {
    if (_disposed) return;
    final reason = switch (change.reason) {
      AVAudioSessionRouteChangeReason.unknown =>
        IosAudioRouteChangeReason.unknown,
      AVAudioSessionRouteChangeReason.newDeviceAvailable =>
        IosAudioRouteChangeReason.newDeviceAvailable,
      AVAudioSessionRouteChangeReason.oldDeviceUnavailable =>
        IosAudioRouteChangeReason.oldDeviceUnavailable,
      AVAudioSessionRouteChangeReason.categoryChange =>
        IosAudioRouteChangeReason.categoryChange,
      AVAudioSessionRouteChangeReason.override =>
        IosAudioRouteChangeReason.override,
      AVAudioSessionRouteChangeReason.wakeFromSleep =>
        IosAudioRouteChangeReason.wakeFromSleep,
      AVAudioSessionRouteChangeReason.noSuitableRouteForCategory =>
        IosAudioRouteChangeReason.noSuitableRouteForCategory,
      AVAudioSessionRouteChangeReason.routeConfigurationChange =>
        IosAudioRouteChangeReason.routeConfigurationChange,
    };
    _routeChanges.add(
      IosAudioRouteChangeEvent(
        reason: reason,
        noisy: reason == IosAudioRouteChangeReason.oldDeviceUnavailable,
        observedAt: DateTime.now(),
      ),
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _started = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    unawaited(_interruptions.close());
    unawaited(_routeChanges.close());
  }
}
