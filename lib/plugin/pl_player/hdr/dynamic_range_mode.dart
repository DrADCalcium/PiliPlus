/// 视频动态范围策略。
///
/// 只持久化用户明确选择的全局策略，不记录某次播放的临时失败或自动降级结果。
enum DynamicRangeMode {
  auto(
    storageValue: 'auto',
    label: '自动',
    description: '尊重画质与网络偏好，优先选择可正确播放的片源',
  ),
  preferHdr(
    storageValue: 'preferHdr',
    label: '优先 HDR',
    description: '同等限制下优先 HDR10 或 HLG 片源',
  ),
  preferDolbyVision(
    storageValue: 'preferDolbyVision',
    label: '优先杜比视界',
    description: '在授权和画质限制内优先原生杜比视界或已验证的映射路径',
  ),
  forceSdr(
    storageValue: 'forceSdr',
    label: '强制 SDR',
    description: '屏蔽 HDR 输出，选取安全的 SDR 片源或已验证的 SDR 转换路径',
  );

  const DynamicRangeMode({
    required this.storageValue,
    required this.label,
    required this.description,
  });

  /// 写入设置存储的稳定标识，不随枚举声明顺序变化。
  final String storageValue;

  final String label;
  final String description;

  /// 未设置、旧值或无法识别时的安全回退策略。
  static const DynamicRangeMode fallback = auto;

  /// 解析持久化值。未知字符串、旧数值或其他类型统一回退到 [auto]，
  /// 且不会修改存储内容。
  static DynamicRangeMode fromStorage(Object? value) {
    if (value is String) {
      for (final mode in values) {
        if (mode.storageValue == value) {
          return mode;
        }
      }
    }
    return fallback;
  }
}
