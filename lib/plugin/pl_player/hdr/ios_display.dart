import 'dart:async';
import 'dart:io' show Platform;

import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/verification_matrix.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The OS format flags do not establish DV profile support or frame output.
final class IosDisplayInfo {
  IosDisplayInfo._(this._values) : observedAt = DateTime.now();

  factory IosDisplayInfo.fromEvent(Object? event) =>
      IosDisplayInfo._(event is Map ? Map.unmodifiable(event) : const {});

  final Map<Object?, Object?> _values;
  final DateTime observedAt;
  T? _read<T>(String key) => _values[key] is T ? _values[key] as T : null;
  int? _readInt(String key) {
    final value = _values[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    return null;
  }

  double? _headroom(String key) {
    final n = _read<num>(key)?.toDouble();
    return n != null && n.isFinite && n >= 1 ? n : null;
  }

  String? get osVersion => _read<String>('osVersion');
  int? get iosMajor => int.tryParse(osVersion?.split('.').first ?? '');
  bool? get active => _read<bool>('active');

  /// 读取设备型号（`iosInfo.utsname.machine`），只用于精确匹配验证记录，
  /// 不读取任何唯一标识。读取失败或平台不支持时返回 null，按未知安全降级。
  static Future<String?> deviceModel() async {
    if (!Platform.isIOS) return null;
    try {
      final model = (await DeviceInfoPlugin().iosInfo).utsname.machine.trim();
      return model.isEmpty ? null : model;
    } on Object {
      return null;
    }
  }

  /// 是否已经拿到系统返回的屏幕快照。空事件只表示尚未确认。
  bool get reported => osVersion != null && active != null;
  int? get screenId => _readInt('screenId');
  String? get screenName => _read<String>('screenName');
  bool? get eligible => _read<bool>('avPlayerEligible');
  bool? get hdr10 => _read<bool>('hdr10');
  bool? get hlg => _read<bool>('hlg');
  bool? get dolbyVision => _read<bool>('dolbyVision');

  /// 系统事件序号，只用于丢弃迟到的异步查询结果，不参与稳定能力版本。
  int? get revision => _readInt('revision');

  /// 旧显示与帧证据失效计数。仅屏幕/场景迁移、模式变化、前后台和锁屏等
  /// 真实上下文变化时递增；亮度或 EDR 余量波动不会改变它。
  int? get displayEpoch => _readInt('displayEpoch');
  double? get current => _headroom('edrHeadroom');
  double? get potential => _headroom('potentialHeadroom');

  bool sameSnapshotAs(IosDisplayInfo other) =>
      osVersion == other.osVersion &&
      active == other.active &&
      screenId == other.screenId &&
      screenName == other.screenName &&
      eligible == other.eligible &&
      hdr10 == other.hdr10 &&
      hlg == other.hlg &&
      dolbyVision == other.dolbyVision &&
      current == other.current &&
      potential == other.potential &&
      revision == other.revision &&
      displayEpoch == other.displayEpoch;

  /// 用于失败记录与路由重算的能力变化标识。只包含会影响判定的稳定字段，
  /// 不包含会随亮度瞬时变化的 EDR 余量，避免短暂波动导致重复放行。
  String get capabilityVersion => [
    'ios=${osVersion ?? "-"}',
    'active=${active ?? "-"}',
    'screen=${screenId ?? "-"}',
    'screenName=${screenName ?? "-"}',
    'eligible=${eligible ?? "-"}',
    'hdr10=${hdr10 ?? "-"}',
    'hlg=${hlg ?? "-"}',
    'dv=${dolbyVision ?? "-"}',
  ].join('|');

  bool sameCapabilityAs(IosDisplayInfo other) =>
      capabilityVersion == other.capabilityVersion;

  /// 精确验证用的显示能力快照。缺少前台、屏幕、格式或 EDR 信息时返回
  /// null，未知信息不能匹配真机验证记录。
  DisplayCapabilityKey? get displayCapabilityKey {
    if (!reported || active != true || screenId == null) return null;
    final major = iosMajor;
    final avPlayerEligible = eligible;
    final hasHdr10 = hdr10;
    final hasHlg = hlg;
    final hasDolbyVision = dolbyVision;
    if (major == null ||
        avPlayerEligible == null ||
        hasHdr10 == null ||
        hasHlg == null ||
        hasDolbyVision == null) {
      return null;
    }
    final kind = switch (screenName) {
      'Built-in Display' => DisplayKind.builtIn,
      'External Display' => DisplayKind.external,
      _ => null,
    };
    if (kind == null) return null;
    final bool? edrAvailable = major < 16
        ? false
        : potential == null
        ? null
        : potential! > 1;
    if (edrAvailable == null) return null;
    return DisplayCapabilityKey(
      hdr10: hasHdr10,
      hlg: hasHlg,
      dolbyVision: hasDolbyVision,
      avPlayerEligible: avPlayerEligible,
      edrAvailable: edrAvailable,
      kind: kind,
    );
  }

  VerificationEnvironment? verificationEnvironment({required String device}) {
    final displayKey = displayCapabilityKey;
    final version = osVersion;
    final id = device.trim();
    if (displayKey == null ||
        version == null ||
        version.trim().isEmpty ||
        id.isEmpty) {
      return null;
    }
    return VerificationEnvironment(
      device: id,
      osVersion: version,
      display: displayKey,
    );
  }

  /// Current headroom can remain at 1 until a layer requests EDR.
  /// Only potential headroom gates a trial, never a successful output label.
  ///
  /// 真机原生与映射集合默认是空集，只能由 [verification] 按设备、系统版本、
  /// 显示能力、Profile、封装和后端精确匹配得到；调用方显式传入的集合仅用于
  /// 已有的测试或受控入口。系统 AVPlayer 路线固定按 [VerificationContainer.hlsFmp4]
  /// 匹配，[container] 仅描述 mpv 直接播放的源封装（默认为在线 DASH fMP4）。
  PlaybackCapabilities capabilities({
    Set<DolbyPlayback> verifiedNative = const {},
    Set<DolbyPlayback> verifiedMapping = const {},
    VerificationMatrix verification = VerificationMatrix.empty,
    String? device,
    VerificationContainer? container,
  }) {
    final visible = active == true && screenId != null;
    final major = iosMajor;
    // iOS 15 可以使用系统播放路径，但不开放插件 EDR，记为明确不可用。
    final edrAvailable = major != null && major < 16
        ? false
        : visible && potential != null
        ? potential! > 1
        : null;
    final canTryEdr = visible &&
        major != null &&
        major >= 16 &&
        edrAvailable == true;
    final environment = verificationEnvironment(device: device ?? '');
    final mpvContainer = container ?? VerificationContainer.dashFmp4;
    final matrixNative = environment != null
        ? verification.verifiedNative(
            environment: environment,
            container: VerificationContainer.hlsFmp4,
          )
        : const <DolbyPlayback>{};
    final matrixMapping = environment != null
        ? verification.verifiedMapping(
            environment: environment,
            container: mpvContainer,
          )
        : const <DolbyPlayback>{};
    // 稳定能力版本只包含影响路由判定的稳定字段，不包含当前 EDR 余量、
    // 由余量派生的试播集合或会随亮度变化的 EDR 布尔值，避免屏幕亮度瞬时
    // 下降触发连续切流。精确验证仍使用包含完整显示能力的 environment。
    final display = environment?.display;
    final stableEnvironment = environment == null || display == null
        ? '-'
        : [
            environment.device.trim(),
            environment.osVersion.trim(),
            display.kind.name,
            'hdr10=${display.hdr10 ? 1 : 0}',
            'hlg=${display.hlg ? 1 : 0}',
            'dv=${display.dolbyVision ? 1 : 0}',
            'av=${display.avPlayerEligible ? 1 : 0}',
          ].join(':');
    final nativeNames =
        {...verifiedNative, ...matrixNative}.map((e) => e.name).toList()..sort();
    final mappedNames =
        {...verifiedMapping, ...matrixMapping}.map((e) => e.name).toList()
          ..sort();
    final stableVersion = [
      capabilityVersion,
      'device=${device?.trim() ?? '-'}',
      'container=${mpvContainer.name}',
      'env=$stableEnvironment',
      'native=${nativeNames.join(",")}',
      'mapped=${mappedNames.join(",")}',
    ].join('|');
    return PlaybackCapabilities(
      iosMajor: major,
      edrAvailable: edrAvailable,
      avPlayerEligible: visible ? eligible : null,
      pq: visible && hdr10 == true,
      hlg: visible && hlg == true,
      nativeProfiles: dolbyVision == true
          ? Set.unmodifiable({...verifiedNative, ...matrixNative})
          : const {},
      mappedProfiles: Set.unmodifiable({...verifiedMapping, ...matrixMapping}),
      // The bundled mpv/libplacebo EDR path can request a reshaping pass on
      // iOS 16+. This only permits a masked trial; it is never recorded as a
      // verified native or device-proven mapping capability.
      trialProfiles: canTryEdr
          ? const {
              DolbyPlayback.profile5,
              DolbyPlayback.profile81,
              DolbyPlayback.profile84,
            }
          : const {},
      verification: verification,
      verificationEnvironment: environment,
      container: mpvContainer,
      capabilityVersion: stableVersion,
    );
  }

  String get report {
    String flag(bool? value) => switch (value) {
      true => '是',
      false => '否',
      null => '未知',
    };
    String number(double? value) => value?.toStringAsFixed(2) ?? '未知';
    final screen = switch (screenName) {
      'Built-in Display' => '内置屏',
      'External Display' => '外接屏',
      _ => '未知',
    };
    final edr = iosMajor == null
        ? null
        : iosMajor! < 16
        ? false
        : capabilities().edrAvailable;
    return [
      'iOS ${osVersion ?? "未知"} · 前台 ${flag(active)} · $screen ${screenId ?? ""}',
      'AVPlayer HDR 资格 ${flag(eligible)} · HDR10 ${flag(hdr10)} · HLG ${flag(hlg)} · Dolby Vision ${flag(dolbyVision)}',
      'EDR 余量 当前 ${number(current)} / 潜在 ${number(potential)} · EDR 候选 ${flag(edr)}',
      'SDR 纹理可用 · 原生 DV Profile 与实际 HDR 输出未验证',
    ].join('\n');
  }
}

/// One subscription for the shared player, independent of page rebuilds.
final class IosDisplayMonitor extends ValueNotifier<IosDisplayInfo> {
  IosDisplayMonitor() : super(IosDisplayInfo.fromEvent(null));

  static const _channel = MethodChannel('media_kit_hdr/surface');
  static const _events = EventChannel('media_kit_hdr/surface/events');
  static final _recent = <IosDisplayInfo>[];
  StreamSubscription<dynamic>? _subscription;
  Future<IosDisplayInfo>? _pendingRefresh;
  int _refreshRequest = 0;
  int _eventSerial = 0;
  bool _disposed = false;

  static Future<IosDisplayInfo> query() async {
    try {
      return IosDisplayInfo.fromEvent(
        await _channel
            .invokeMethod<Object?>('displayCapabilities')
            .timeout(const Duration(seconds: 2)),
      );
    } on Object {
      return IosDisplayInfo.fromEvent(null);
    }
  }

  /// 只建立一个事件订阅；重复调用不会叠加监听。
  void start() {
    if (_disposed || _subscription != null) return;
    _subscription = _events.receiveBroadcastStream().listen(
      _update,
      onError: (Object _) => _update(null),
      onDone: () {
        _subscription = null;
        _update(null);
      },
    );
  }

  /// 首播尚未收到事件时主动查询一次，查询本身有 2 秒超时。
  /// [force] 用于前后台切换或屏幕迁移后的重新查询。
  /// 查询期间若有更新的系统事件到达，或已有更新序号的事件快照，旧查询结果
  /// 不会覆盖当前值。
  Future<IosDisplayInfo> refresh({bool force = false}) {
    if (_disposed) return Future<IosDisplayInfo>.value(value);
    if (!force && value.reported) return Future<IosDisplayInfo>.value(value);
    if (!force && _pendingRefresh != null) return _pendingRefresh!;
    if (force) _pendingRefresh = null;
    final request = ++_refreshRequest;
    final eventSerial = _eventSerial;
    late final Future<IosDisplayInfo> future;
    future = () async {
      final info = await query();
      if (_disposed || request != _refreshRequest) return value;
      if (eventSerial != _eventSerial) {
        // 事件比这次查询更新；只有明确更高的系统序号才能覆盖当前值。
        if (info.reported && _isNewerRevision(info, value)) {
          _record(info);
        }
        return value;
      }
      if (!force && value.reported) return value;
      if (info.reported) {
        final current = value;
        if (_isNewerRevision(info, current) ||
            current.revision == null ||
            info.revision == null) {
          _record(info);
          return info;
        }
        return current;
      }
      return info;
    }();
    if (!force) {
      _pendingRefresh = future;
      unawaited(
        future.whenComplete(() {
          if (identical(_pendingRefresh, future)) _pendingRefresh = null;
        }),
      );
    }
    return future;
  }

  bool _isNewerRevision(IosDisplayInfo candidate, IosDisplayInfo current) {
    final next = candidate.revision;
    final previous = current.revision;
    if (next == null) return false;
    if (previous == null) return !current.reported || candidate.reported;
    return next > previous;
  }

  void _update(Object? event) {
    if (_disposed) return;
    _eventSerial++;
    if (event == null) {
      _record(IosDisplayInfo.fromEvent(null), allowStale: true);
      return;
    }
    _record(IosDisplayInfo.fromEvent(event));
  }

  void _record(IosDisplayInfo info, {bool allowStale = false}) {
    if (_disposed) return;
    final current = value;
    if (!allowStale) {
      final nextRevision = info.revision;
      final currentRevision = current.revision;
      if (nextRevision != null &&
          currentRevision != null &&
          nextRevision < currentRevision) {
        return;
      }
      if (current.reported && info.sameSnapshotAs(current)) return;
    } else if (!info.reported &&
        !current.reported &&
        info.sameSnapshotAs(current)) {
      return;
    }
    if (_recent.length == 12) _recent.removeAt(0);
    _recent.add(info);
    value = info;
  }

  @override
  void dispose() {
    _disposed = true;
    _refreshRequest++;
    _pendingRefresh = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    super.dispose();
  }

  static Future<String> exportReport() async {
    final snapshot = await query();
    return [
      '导出时的屏幕能力',
      snapshot.report,
      if (_recent.isNotEmpty) '本次应用运行中的播放器屏幕记录',
      for (final info in _recent)
        '${info.observedAt.toIso8601String()}\n${info.report}',
    ].join('\n');
  }
}
