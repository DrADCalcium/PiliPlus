import 'package:PiliPlus/plugin/pl_player/hdr/ios_hdr_mapping.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const mapping = IosHdrMapping();

  test('系统映射启用源色彩空间提示', () {
    expect(mapping.options, [
      ['target-colorspace-hint-mode', 'source'],
    ]);
  });

  double peak(Map<String, String> evidence) =>
      mapping.metadataPeak((key) => evidence[key] ?? '');

  test('取源、输出和目标参数中最高的可信内容峰值', () {
    expect(
      peak({
        'video-target-params/max-luma': '500',
        'video-target-params/max-cll': '700',
        'video-out-params/max-luma': '900',
        'video-out-params/max-cll': '1100',
        'video-params/max-luma': '1300',
        'video-params/max-cll': '1500',
      }),
      1500.0,
    );
  });

  test('接受有效区间两端，忽略非有限数、越界值和非峰值属性', () {
    expect(
      peak({
        'video-target-params/max-cll': '203',
        'video-out-params/max-luma': '10000.1',
        'video-out-params/max-cll': '202.9',
        'video-params/max-luma': 'Infinity',
        'video-params/max-cll': 'NaN',
        'video-target-params/max-fall': '9000',
      }),
      203.0,
    );
    expect(peak({'video-out-params/max-cll': '10000'}), 10000.0);
  });

  test('缺少有效峰值或属性读取失败时使用 PQ 上限', () {
    expect(peak({'video-out-params/max-luma': 'unknown'}), 10000.0);
    expect(mapping.metadataPeak((_) => throw StateError('missing')), 10000.0);
  });
}
