import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';

/// 实际交给播放后端的封装类别。验证记录必须与真实准备好的输入一致，
/// 不能只按画质档位或文件扩展名推断。
///
/// [hlsFmp4] 只对应经登记清单交给 AVPlayer 的系统输入；[dashFmp4] 对应
/// Apple mpv 直接读取的在线 DASH 分轨，两者不能互相顶替。
enum VerificationContainer {
  mp4('MP4'),
  mov('MOV'),
  hlsFmp4('HLS fMP4'),
  dashFmp4('DASH fMP4');

  const VerificationContainer(this.label);
  final String label;
}

/// 实际承担播放的后端。
enum VerificationBackend {
  avPlayer('AVPlayer 系统播放'),
  mpvEdr('mpv EDR'),
  windowsD3d11('mpv D3D11');

  const VerificationBackend(this.label);
  final String label;
}

/// 屏幕类别也会影响验证组合；未知类别不能用来匹配记录。
enum DisplayKind {
  builtIn('内置屏'),
  external('外接屏');

  const DisplayKind(this.label);
  final String label;
}

/// 验证记录的结论。只有 [verified] 才允许自动启用对应路线，
/// [failed] 与 [unknown] 都不放行。
enum VerificationStatus { verified, failed, unknown }

/// 精确匹配用的显示能力快照。只记录稳定的能力布尔值，不包含会随亮度
/// 瞬时变化的 EDR 余量数值。
final class DisplayCapabilityKey {
  const DisplayCapabilityKey({
    required this.hdr10,
    required this.hlg,
    required this.dolbyVision,
    required this.avPlayerEligible,
    required this.edrAvailable,
    required this.kind,
  });

  final bool hdr10;
  final bool hlg;
  final bool dolbyVision;
  final bool avPlayerEligible;

  /// iOS 15 等不能开放 mpv EDR 的组合记为 false；未知时不应构造本键。
  final bool edrAvailable;
  final DisplayKind kind;

  String get token => [
    kind.name,
    'hdr10=${hdr10 ? 1 : 0}',
    'hlg=${hlg ? 1 : 0}',
    'dv=${dolbyVision ? 1 : 0}',
    'av=${avPlayerEligible ? 1 : 0}',
    'edr=${edrAvailable ? 1 : 0}',
  ].join(':');

  @override
  bool operator ==(Object other) =>
      other is DisplayCapabilityKey &&
      hdr10 == other.hdr10 &&
      hlg == other.hlg &&
      dolbyVision == other.dolbyVision &&
      avPlayerEligible == other.avPlayerEligible &&
      edrAvailable == other.edrAvailable &&
      kind == other.kind;

  @override
  int get hashCode => Object.hash(
    hdr10,
    hlg,
    dolbyVision,
    avPlayerEligible,
    edrAvailable,
    kind,
  );

  @override
  String toString() => 'DisplayCapabilityKey($token)';
}

/// 真机验证的设备、系统版本与显示能力组合。各字段都按精确值匹配。
final class VerificationEnvironment {
  const VerificationEnvironment({
    required this.device,
    required this.osVersion,
    required this.display,
  });

  /// 设备型号或硬件标识。缺失或为空时不能匹配任何验证记录。
  final String device;

  /// 完整系统版本号。不能只用大版本推断其他小版本已验证。
  final String osVersion;
  final DisplayCapabilityKey display;

  bool get isComplete =>
      device.trim().isNotEmpty && osVersion.trim().isNotEmpty;

  String get token =>
      '${device.trim()}@${osVersion.trim()}#${display.token}';

  @override
  bool operator ==(Object other) =>
      other is VerificationEnvironment &&
      device.trim() == other.device.trim() &&
      osVersion.trim() == other.osVersion.trim() &&
      display == other.display;

  @override
  int get hashCode =>
      Object.hash(device.trim(), osVersion.trim(), display);

  @override
  String toString() => 'VerificationEnvironment($token)';
}

/// 一条播放路线的六维组合键：设备/系统版本/显示能力/Profile/封装/后端。
final class PlaybackVerificationKey {
  const PlaybackVerificationKey({
    required this.environment,
    required this.profile,
    required this.container,
    required this.backend,
  });

  final VerificationEnvironment environment;
  final DolbyPlayback profile;
  final VerificationContainer container;
  final VerificationBackend backend;

  @override
  bool operator ==(Object other) =>
      other is PlaybackVerificationKey &&
      environment == other.environment &&
      profile == other.profile &&
      container == other.container &&
      backend == other.backend;

  @override
  int get hashCode => Object.hash(environment, profile, container, backend);

  @override
  String toString() =>
      'PlaybackVerificationKey(${environment.token}/${profile.name}/'
      '${container.name}/${backend.name})';
}

/// 真机验证记录。默认不附带任何记录，因此不会凭空放行原生杜比视界。
final class VerificationRecord {
  const VerificationRecord({
    required this.environment,
    required this.profile,
    required this.container,
    required this.backend,
    this.status = VerificationStatus.verified,
    this.evidence = '',
  });

  final VerificationEnvironment environment;
  final DolbyPlayback profile;
  final VerificationContainer container;
  final VerificationBackend backend;

  /// 实测结论。只有 [VerificationStatus.verified] 才允许自动放行。
  final VerificationStatus status;

  /// 脱敏后的证据位置或摘要，不保存地址、令牌或本地私有路径。
  final String evidence;

  PlaybackVerificationKey get key => PlaybackVerificationKey(
    environment: environment,
    profile: profile,
    container: container,
    backend: backend,
  );

  bool matches(PlaybackVerificationKey other) =>
      environment.isComplete && key == other;

  @override
  String toString() => 'VerificationRecord(${key.toString()}/${status.name})';
}

/// 按六维组合精确匹配的验证矩阵。未知组合返回 [VerificationStatus.unknown]，
/// 与失败记录一样不允许自动启用原生路线。
final class VerificationMatrix {
  const VerificationMatrix([this.records = const []]);

  /// 真机未验证前的默认矩阵，没有任何放行记录。
  static const empty = VerificationMatrix();

  final List<VerificationRecord> records;

  bool get isEmpty => records.isEmpty;

  VerificationStatus statusOf(PlaybackVerificationKey key) {
    var verified = false;
    for (final record in records) {
      if (!record.matches(key)) continue;
      if (record.status == VerificationStatus.failed) {
        return VerificationStatus.failed;
      }
      if (record.status == VerificationStatus.verified) {
        verified = true;
      }
    }
    return verified ? VerificationStatus.verified : VerificationStatus.unknown;
  }

  VerificationStatus statusFor({
    required VerificationEnvironment? environment,
    required DolbyPlayback profile,
    required VerificationContainer container,
    required VerificationBackend backend,
  }) {
    if (environment == null || !environment.isComplete) {
      return VerificationStatus.unknown;
    }
    return statusOf(
      PlaybackVerificationKey(
        environment: environment,
        profile: profile,
        container: container,
        backend: backend,
      ),
    );
  }

  bool isVerified({
    required VerificationEnvironment? environment,
    required DolbyPlayback profile,
    required VerificationContainer container,
    required VerificationBackend backend,
  }) => statusFor(
    environment: environment,
    profile: profile,
    container: container,
    backend: backend,
  ) == VerificationStatus.verified;

  /// 系统播放器路线只接受已登记 HLS fMP4 封装与 AVPlayer 后端的成功记录。
  /// 设备、系统版本、显示能力、封装、后端与 Profile 必须全部精确匹配。
  bool isSystemVerified({
    required VerificationEnvironment? environment,
    required DolbyPlayback profile,
  }) => isVerified(
    environment: environment,
    profile: profile,
    container: VerificationContainer.hlsFmp4,
    backend: VerificationBackend.avPlayer,
  );

  /// 返回当前环境、封装和后端下已有真机通过记录的 Profile 集合。
  /// 环境未知时返回空集，调用方不能把它当作已验证。
  Set<DolbyPlayback> verifiedProfiles({
    required VerificationEnvironment? environment,
    required VerificationContainer container,
    required VerificationBackend backend,
  }) {
    if (environment == null || !environment.isComplete) return const {};
    return {
      for (final profile in DolbyPlayback.values)
        if (isVerified(
          environment: environment,
          profile: profile,
          container: container,
          backend: backend,
        ))
          profile,
    };
  }

  /// 当前环境与封装下已有真机通过记录的 AVPlayer 原生 Profile。
  Set<DolbyPlayback> verifiedNative({
    required VerificationEnvironment? environment,
    required VerificationContainer container,
  }) => verifiedProfiles(
    environment: environment,
    container: container,
    backend: VerificationBackend.avPlayer,
  );

  /// 当前环境与封装下已有真机通过记录的 mpv EDR 映射 Profile。
  Set<DolbyPlayback> verifiedMapping({
    required VerificationEnvironment? environment,
    required VerificationContainer container,
  }) => verifiedProfiles(
    environment: environment,
    container: container,
    backend: VerificationBackend.mpvEdr,
  );

  VerificationMatrix adding(VerificationRecord record) =>
      VerificationMatrix([...records, record]);
}
