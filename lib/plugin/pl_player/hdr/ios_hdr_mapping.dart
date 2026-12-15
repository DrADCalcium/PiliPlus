/// iOS HDR 通过 Core Animation 应用系统映射。
final class IosHdrMapping {
  const IosHdrMapping();

  List<List<String>> get options => const [
    ['target-colorspace-hint-mode', 'source'],
  ];

  /// 允许参与峰值判定的 mpv 完整键名。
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

  /// 取 mpv 报告的最高可信内容峰值。没有证据时使用 PQ 上限。
  double metadataPeak(String Function(String) read) {
    double? peak;
    for (final key in _peakEvidenceKeys) {
      final String raw;
      try {
        raw = read(key).trim();
      } on Object {
        continue;
      }
      if (raw.length > 24) continue;
      final value = double.tryParse(raw);
      if (value == null ||
          !value.isFinite ||
          value < _minTrustedPeak ||
          value > _pqLimit) {
        continue;
      }
      if (peak == null || value > peak) peak = value;
    }
    return peak ?? _pqLimit;
  }
}
