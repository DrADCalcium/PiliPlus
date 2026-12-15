import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/ios_display.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/ios_surface.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

String _waitFailureReason(
  IosOutputEvaluation evaluation, {
  required bool timeout,
}) {
  final failure = evaluation.failure?.trim();
  final hasFailure = failure != null && failure.isNotEmpty;
  final headline = timeout
      ? (hasFailure ? '等待首帧超时（5秒）：$failure' : '等待首帧超时（5秒）')
      : (hasFailure ? failure : '不安全的色彩输出');
  return headline;
}

/// One platform view per open attempt. It must stay in the tree while the
/// loading mask is replaced by controls, including a paused first frame.
final class IosVideoMount {
  IosVideoMount(
    this.owner,
    this.session,
    this.onFailure, {
    this.onChanged,
    this.display,
    this.dolbyMode,
  });

  final Object owner;
  final int session;
  final void Function(String) onFailure;
  final VoidCallback? onChanged;
  final IosDisplayMonitor? display;
  final DolbyPlayback? dolbyMode;
  final _created = Completer<int?>();
  bool _cancelled = false;
  bool _failed = false;
  bool _checking = false;
  bool _pendingInspect = false;
  bool _displayListening = false;
  bool _inactive = false;
  bool _requeryInFlight = false;
  bool _requeryPending = false;
  int _checkGeneration = 0;
  DateTime? _unsafeSince;
  String? _lastDisplayCapability;
  int? _lastDisplayEpoch;
  int? _lastForegroundScreenId;
  String? _lastForegroundScreenName;
  IosHdrSurface? _surface;
  IosVideoOutput? _output;
  Timer? _supervision;
  IosOutputEvaluation _observation = IosOutputEvaluation.unknown;
  OutputStage stage = OutputStage.mounting;

  IosOutputEvaluation get observation => _observation;

  /// True when the latest captured failure was a VideoToolbox output that
  /// dropped below 10-bit (for example an 8-bit BGRA fallback). Upper layers
  /// can use this to retry with controlled high-precision software decoding.
  bool get hardwareBitDepthRejected => _observation.hardwareBitDepthRejected;

  bool get presented =>
      !_cancelled &&
      !_failed &&
      !_inactive &&
      stage == OutputStage.firstFrame &&
      _observation.safe;

  bool get _displayActive {
    final monitor = display;
    if (monitor == null) return true;
    return monitor.value.active == true;
  }

  void _notify() {
    try {
      onChanged?.call();
    } on Object {
      // A late rebuild callback must not escape the inspection timer.
    }
  }

  void _setStage(OutputStage next) {
    if (stage == next) return;
    stage = next;
    _notify();
  }

  void _setObservation(IosOutputEvaluation next) {
    final previous = _observation;
    _observation = next;
    if (previous.safe != next.safe ||
        previous.failure != next.failure ||
        previous.confirmed != next.confirmed) {
      _notify();
    }
  }

  Widget buildView() => IgnorePointer(
    child: UiKitView(
      key: ObjectKey(this),
      viewType: IosHdrSurface.viewType,
      onPlatformViewCreated: (id) {
        if (_cancelled) return;
        if (_created.isCompleted) {
          onFailure('视频宿主已被替换');
          return;
        }
        _created.complete(id);
      },
    ),
  );

  Future<void> waitForHost() async {
    const limit = Duration(seconds: 5);
    final elapsed = Stopwatch()..start();
    final id = await _created.future.timeout(limit);
    // The platform view ID can arrive before UIKit puts the layer in a
    // window. Never hand mpv a zero-sized surface.
    while (!_cancelled && id != null) {
      final remaining = limit - elapsed.elapsed;
      if (remaining <= Duration.zero) throw TimeoutException('Host not ready');
      if (await IosHdrSurface.hostReady(id).timeout(remaining)) {
        if (_cancelled) break;
        _setStage(OutputStage.hostReady);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    throw StateError('Host cancelled');
  }

  Future<IosVideoOutput> bind(
    NativePlayer player,
    String? hwdec, {
    String? vf,
  }) async {
    final id = await _created.future;
    if (_cancelled || id == null) throw StateError('Host cancelled');
    final surface = _surface = IosHdrSurface(
      player,
      onError: (_) {
        if (!_cancelled) onFailure('原生视频图层配置失败');
      },
    );
    if (!await surface.attach(id, hwdec: hwdec, vf: vf) || _cancelled) {
      await surface.detach();
      throw StateError('Surface rejected');
    }
    _setStage(OutputStage.attached);
    return IosVideoOutput(player);
  }

  Future<void> waitForFrame(IosVideoOutput output) async {
    final player = output.player;
    final loading = Stopwatch()..start();
    while (!_cancelled) {
      final count = int.tryParse(player.getProperty('track-list/count'));
      if (count != null && count > 0) break;
      if (loading.elapsed > const Duration(seconds: 15)) {
        _setObservation(_observation.markUnsafe('视频轨道加载超时', fatal: true));
        throw TimeoutException('No media tracks');
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    if (_cancelled) return;
    final surface = _surface!;
    if (!await surface.awaitVideoOutput()) {
      _setObservation(_observation.markUnsafe('视频输出未启动', fatal: true));
      throw StateError('Output not started');
    }
    if (_cancelled) return;
    _setStage(OutputStage.started);
    final rendering = Stopwatch()..start();
    final fatalSince = Stopwatch();
    while (!_cancelled) {
      final layer = await surface.layerEvidence();
      if (_cancelled) return;
      final evaluation = evaluateIosOutput(
        player,
        layer,
        mode: dolbyMode,
      );
      if (_cancelled) return;
      _setObservation(evaluation);
      if (evaluation.safe) {
        _setStage(OutputStage.firstFrame);
        output.markPresented();
        _startSupervision(output);
        return;
      }
      // Keep the loading mask until mpv colour parameters and the native
      // layer agree on a presented high-precision frame.
      if (evaluation.fatal) {
        // A fresh output can briefly report an 8-bit fallback before the
        // colour negotiation settles; recheck briefly before aborting.
        if (!fatalSince.isRunning) fatalSince.start();
        if (fatalSince.elapsed > const Duration(milliseconds: 1200)) {
          final reason = _waitFailureReason(evaluation, timeout: false);
          _setObservation(evaluation.markUnsafe(reason, fatal: true));
          throw StateError(reason);
        }
      } else if (fatalSince.isRunning) {
        fatalSince
          ..stop()
          ..reset();
      }
      if (rendering.elapsed > const Duration(seconds: 5)) {
        final reason = _waitFailureReason(evaluation, timeout: true);
        _setObservation(evaluation.markUnsafe(reason, fatal: true));
        throw TimeoutException(reason);
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  void _startSupervision(IosVideoOutput output) {
    _output = output;
    final monitor = display;
    if (!_displayListening && monitor != null) {
      monitor.addListener(_onDisplayChanged);
      _displayListening = true;
    }
    final info = monitor?.value;
    _lastDisplayCapability = info?.capabilityVersion;
    _lastDisplayEpoch = info?.displayEpoch;
    if (info?.active == true) {
      _lastForegroundScreenId = info?.screenId;
      _lastForegroundScreenName = info?.screenName;
    }
    if (monitor != null && monitor.value.active != true) {
      _markInactive();
    }
    _supervision ??= Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => unawaited(_inspect()),
    );
  }

  void _onDisplayChanged() {
    if (_cancelled || _failed) return;
    final monitor = display;
    if (monitor == null) return;
    final info = monitor.value;
    final active = info.active == true;
    final capability = info.capabilityVersion;
    final epoch = info.displayEpoch;
    final previousCapability = _lastDisplayCapability;
    final previousEpoch = _lastDisplayEpoch;
    _lastDisplayCapability = capability;
    _lastDisplayEpoch = epoch;
    if (!active) {
      _markInactive();
      return;
    }
    final wasInactive = _inactive;
    _inactive = false;
    final screenChanged = _noteForegroundScreen(info);
    final capabilityChanged =
        previousCapability != null && previousCapability != capability;
    final epochChanged =
        epoch != null && previousEpoch != null && epoch != previousEpoch;
    if (wasInactive || screenChanged || capabilityChanged || epochChanged) {
      _invalidateDisplayEvidence(
        wasInactive
            ? '应用回到前台，等待新帧确认'
            : screenChanged
            ? '屏幕已变化，等待新帧确认'
            : '显示能力或画面证据已变化，等待新帧确认',
      );
      _requestRequery();
    }
    // 仅亮度或 EDR 余量变化时保留当前图层证据，由周期检查重新审查颜色。
    // 不在这里按每个余量事件重置证据或切流。
  }

  bool _noteForegroundScreen(IosDisplayInfo info) {
    final id = info.screenId;
    final name = info.screenName;
    final previousId = _lastForegroundScreenId;
    final previousName = _lastForegroundScreenName;
    final changed =
        previousId != null &&
        id != null &&
        (id != previousId ||
            (name != null && previousName != null && name != previousName));
    if (id != null) {
      _lastForegroundScreenId = id;
      _lastForegroundScreenName = name;
    }
    return changed;
  }

  void _markInactive() {
    if (_cancelled || _failed || _inactive) return;
    _inactive = true;
    _checkGeneration++;
    _pendingInspect = false;
    _unsafeSince = null;
    _setObservation(_invalidatedObservation(_observation, '应用不在前台'));
    if (stage == OutputStage.firstFrame) {
      _setStage(OutputStage.started);
    }
  }

  void _invalidateDisplayEvidence(String reason) {
    if (_cancelled || _failed) return;
    _checkGeneration++;
    _pendingInspect = false;
    _unsafeSince = DateTime.now();
    _setObservation(_invalidatedObservation(_observation, reason));
    if (stage == OutputStage.firstFrame) {
      _setStage(OutputStage.started);
    }
    unawaited(_inspect());
  }

  IosOutputEvaluation _invalidatedObservation(
    IosOutputEvaluation previous,
    String reason,
  ) => IosOutputEvaluation(
    safe: false,
    fatal: false,
    confirmed: ConfirmedOutput.unknown,
    failure: reason,
    sourcePrimaries: previous.sourcePrimaries,
    sourceGamma: previous.sourceGamma,
    filterPrimaries: previous.filterPrimaries,
    filterGamma: previous.filterGamma,
    targetPrimaries: previous.targetPrimaries,
    targetGamma: previous.targetGamma,
    decoder: previous.decoder,
    sourcePixelFormat: previous.sourcePixelFormat,
    filterPixelFormat: previous.filterPixelFormat,
    sourceHwPixelFormat: previous.sourceHwPixelFormat,
    filterHwPixelFormat: previous.filterHwPixelFormat,
    sourceColormatrix: previous.sourceColormatrix,
    filterColormatrix: previous.filterColormatrix,
    currentVo: previous.currentVo,
    voConfigured: previous.voConfigured,
    sourceBitDepth: previous.sourceBitDepth,
    filterBitDepth: previous.filterBitDepth,
    layer: null,
    reshapingStatus:
        previous.reshapingStatus == IosReshapingStatus.notApplicable
        ? IosReshapingStatus.notApplicable
        : IosReshapingStatus.unchecked,
    hardwareBitDepthRejected: false,
  );

  Future<void> _inspect() async {
    final output = _output;
    final surface = _surface;
    if (_cancelled || _failed || output == null || surface == null) {
      return;
    }
    if (!_displayActive) {
      _markInactive();
      return;
    }
    if (_checking) {
      _pendingInspect = true;
      return;
    }
    _checking = true;
    final generation = _checkGeneration;
    try {
      final layer = await surface.layerEvidence();
      if (_cancelled || _failed || generation != _checkGeneration) return;
      final evaluation = evaluateIosOutput(
        output.player,
        layer,
        mode: dolbyMode,
      );
      if (_cancelled || _failed || generation != _checkGeneration) return;
      if (evaluation.safe) {
        _unsafeSince = null;
        _setObservation(evaluation);
        if (stage != OutputStage.firstFrame) {
          _setStage(OutputStage.firstFrame);
        }
        return;
      }
      _setObservation(evaluation);
      if (stage == OutputStage.firstFrame) {
        _setStage(OutputStage.started);
      }
      // 非致命不安全先保留短暂防抖；前台持续不安全超过上限后只触发
      // 一次失败恢复。后台由 _markInactive 清空计时，不累计时间，且
      // 遮罩保留到重新通过颜色审查，不在验证前露出画面。
      _unsafeSince ??= DateTime.now();
      final unsafeFor = DateTime.now().difference(_unsafeSince!);
      if (evaluation.fatal || unsafeFor > const Duration(seconds: 4)) {
        _fail(evaluation.failure ?? '视频输出不再安全');
      }
    } on Object {
      if (!_cancelled && !_failed && generation == _checkGeneration) {
        const failure = '视频输出状态检查失败';
        _setObservation(_invalidatedObservation(_observation, failure));
        if (stage == OutputStage.firstFrame) {
          _setStage(OutputStage.started);
        }
        _unsafeSince ??= DateTime.now();
        if (DateTime.now().difference(_unsafeSince!) >
            const Duration(seconds: 4)) {
          _fail(failure);
        }
      }
    } finally {
      _checking = false;
      if (_pendingInspect && !_cancelled && !_failed) {
        _pendingInspect = false;
        unawaited(_inspect());
      }
    }
  }

  void _requestRequery() {
    final monitor = display;
    if (monitor == null || _cancelled) return;
    if (_requeryInFlight) {
      _requeryPending = true;
      return;
    }
    _requeryInFlight = true;
    unawaited(() async {
      try {
        await monitor.refresh(force: true);
      } on Object {
        // 查询失败时保持安全遮罩，等待现有事件通道或下一次系统事件。
      }
      _requeryInFlight = false;
      if (_requeryPending && !_cancelled) {
        _requeryPending = false;
        _requestRequery();
      }
    }());
  }

  void _fail(String reason) {
    if (_failed || _cancelled) return;
    _failed = true;
    _setObservation(_observation.markUnsafe(reason, fatal: true));
    _setStage(OutputStage.failed);
    onFailure(reason);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _pendingInspect = false;
    _requeryPending = false;
    _inactive = false;
    _checkGeneration++;
    _supervision?.cancel();
    _supervision = null;
    if (_displayListening) {
      display?.removeListener(_onDisplayChanged);
      _displayListening = false;
    }
    _lastForegroundScreenId = null;
    _lastForegroundScreenName = null;
    _lastDisplayCapability = null;
    _lastDisplayEpoch = null;
    _output = null;
    if (!_created.isCompleted) _created.complete(null);
  }

  Future<void> detach() async {
    cancel();
    final surface = _surface;
    await surface?.detach();
    _surface = null;
    _setStage(OutputStage.detached);
  }
}

/// Supplies subtitles with the existing player, without creating a texture.
final class IosVideoOutput extends PlatformVideoController {
  IosVideoOutput(Player player)
    : super(player, const VideoControllerConfiguration());

  @override
  Future<void>? setSize({int? width, int? height}) => null;

  void markPresented() {
    if (!waitUntilFirstFrameRenderedCompleter.isCompleted) {
      waitUntilFirstFrameRenderedCompleter.complete();
    }
  }

  void dispose() {
    id.dispose();
    rect.dispose();
  }
}
