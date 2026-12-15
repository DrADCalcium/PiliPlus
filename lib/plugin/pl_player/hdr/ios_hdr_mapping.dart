/// iOS HDR 播放的映射参数策略。
///
/// 默认走系统映射路径，只在原有参数后追加色彩空间提示；
/// `useMpv` 为 true 时走实验性的 mpv 映射参数，仅用于对照，不代表实测结论。
final class IosHdrMapping {
  const IosHdrMapping({
    this.useMpv = const bool.fromEnvironment('IOS_HDR_MPV_MAPPING'),
  });

  final bool useMpv;

  /// 需要追加到播放器参数后的键值对，保持原有 BT2020 容器，不设置 trc，也不改动 vf。
  List<List<String>> get options => useMpv
      ? const [
          ['target-peak', '600'],
          ['tone-mapping', 'spline'],
          ['gamut-mapping-mode', 'perceptual'],
          [
            'target-gamut',
            '0.680,0.320,0.265,0.690,0.150,0.060,0.3127,0.3290',
          ],
        ]
      : const [
          ['target-colorspace-hint-mode', 'source'],
        ];

  /// 允许参与峰值判定的 mpv 完整键名，按同值时优先目标、再输出、最后视频参数排序。
  static const List<String> _peakEvidenceKeys = [
    'video-target-params/max-luma',
    'video-target-params/max-cll',
    'video-out-params/max-luma',
    'video-out-params/max-cll',
    'video-params/max-luma',
    'video-params/max-cll',
  ];

  static const double _minTrustedPeak = 203;
  static const double _pqLimit = 10000;

  /// 生成映射元数据参数。
  ///
  /// 对照路径只返回 `{'systemMapping': false}`。
  /// 默认路径从白名单证据键中取可信最高峰值（203 到 10000 之间的有限数），
  /// 同值优先目标参数；全部缺失时回退到 PQ 上限 10000.0。
  Map<String, Object> metadataArguments(Map<String, String> evidence) {
    if (useMpv) {
      return const {'systemMapping': false};
    }
    var peak = _pqLimit;
    var peakSource = 'pq-limit';
    var found = false;
    for (final key in _peakEvidenceKeys) {
      final raw = evidence[key];
      if (raw == null) continue;
      final value = double.tryParse(raw.trim());
      if (value == null ||
          !value.isFinite ||
          value < _minTrustedPeak ||
          value > _pqLimit) {
        continue;
      }
      if (!found || value > peak) {
        found = true;
        peak = value;
        peakSource = key;
      }
    }
    return {
      'systemMapping': true,
      'metadataPeak': peak,
      'peakSource': peakSource,
    };
  }
}
