import 'package:PiliPlus/plugin/pl_player/hdr/ios_hdr_mapping.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('IosHdrMapping 参数路径互斥', () {
    test('默认路径只追加系统色彩空间提示，不设置固定峰值或曲线', () {
      final options = const IosHdrMapping(useMpv: false).options;
      expect(options, [
        ['target-colorspace-hint-mode', 'source'],
      ]);
      final keys = options.map((pair) => pair.first).toSet();
      expect(keys.contains('target-peak'), isFalse);
      expect(keys.contains('tone-mapping'), isFalse);
      expect(keys.contains('target-gamut'), isFalse);
      expect(keys.contains('trc'), isFalse);
      expect(keys.contains('vf'), isFalse);
    });

    test('对照路径只追加四项实验参数，不设置 trc 或改动 vf', () {
      final options = const IosHdrMapping(useMpv: true).options;
      expect(options, [
        ['target-peak', '600'],
        ['tone-mapping', 'spline'],
        ['gamut-mapping-mode', 'perceptual'],
        [
          'target-gamut',
          '0.680,0.320,0.265,0.690,0.150,0.060,0.3127,0.3290',
        ],
      ]);
      final keys = options.map((pair) => pair.first).toSet();
      expect(keys.contains('target-colorspace-hint-mode'), isFalse);
      expect(keys.contains('trc'), isFalse);
      expect(keys.contains('vf'), isFalse);
    });

    test('默认构造的 useMpv 跟随环境常量', () {
      const mapping = IosHdrMapping();
      expect(
        mapping.useMpv,
        const bool.fromEnvironment('IOS_HDR_MPV_MAPPING'),
      );
    });

    test('两路 metadataArguments 返回结构互斥', () {
      final evidence = {
        'video-target-params/max-luma': '1000',
        'video-out-params/max-luma': '800',
      };
      final system = const IosHdrMapping(
        useMpv: false,
      ).metadataArguments(evidence);
      expect(system, {
        'systemMapping': true,
        'metadataPeak': 1000.0,
        'peakSource': 'video-target-params/max-luma',
      });

      final mpv = const IosHdrMapping(
        useMpv: true,
      ).metadataArguments(evidence);
      expect(mpv, {'systemMapping': false});
    });
  });

  group('IosHdrMapping 峰值证据解析', () {
    const mapping = IosHdrMapping(useMpv: false);

    test('没有证据时回退到 PQ 上限', () {
      expect(mapping.metadataArguments(const {}), {
        'systemMapping': true,
        'metadataPeak': 10000.0,
        'peakSource': 'pq-limit',
      });
    });

    test('接受上下边界值 203 和 10000', () {
      expect(
        mapping.metadataArguments({
          'video-target-params/max-luma': '203',
        }),
        {
          'systemMapping': true,
          'metadataPeak': 203.0,
          'peakSource': 'video-target-params/max-luma',
        },
      );
      expect(
        mapping.metadataArguments({
          'video-params/max-cll': '10000',
        }),
        {
          'systemMapping': true,
          'metadataPeak': 10000.0,
          'peakSource': 'video-params/max-cll',
        },
      );
    });

    test('取六个白名单键中的可信最高值', () {
      final result = mapping.metadataArguments({
        'video-target-params/max-luma': '500',
        'video-target-params/max-cll': '700',
        'video-out-params/max-luma': '900',
        'video-out-params/max-cll': '1100',
        'video-params/max-luma': '1300',
        'video-params/max-cll': '1500',
      });
      expect(result, {
        'systemMapping': true,
        'metadataPeak': 1500.0,
        'peakSource': 'video-params/max-cll',
      });
    });

    test('最高值相同时优先目标参数，再输出参数，最后视频参数', () {
      expect(
        mapping.metadataArguments({
          'video-target-params/max-luma': '900',
          'video-target-params/max-cll': '900',
          'video-out-params/max-luma': '900',
          'video-out-params/max-cll': '900',
          'video-params/max-luma': '900',
          'video-params/max-cll': '900',
        }),
        {
          'systemMapping': true,
          'metadataPeak': 900.0,
          'peakSource': 'video-target-params/max-luma',
        },
      );
      expect(
        mapping.metadataArguments({
          'video-out-params/max-luma': '800',
          'video-params/max-luma': '800',
        }),
        {
          'systemMapping': true,
          'metadataPeak': 800.0,
          'peakSource': 'video-out-params/max-luma',
        },
      );
    });

    test('非法值被忽略：非数字、空串、非有限数、越界值', () {
      final result = mapping.metadataArguments({
        'video-target-params/max-luma': 'abc',
        'video-target-params/max-cll': '',
        'video-out-params/max-luma': 'NaN',
        'video-out-params/max-cll': 'Infinity',
        'video-params/max-luma': '202.9',
        'video-params/max-cll': '10000.1',
      });
      expect(result, {
        'systemMapping': true,
        'metadataPeak': 10000.0,
        'peakSource': 'pq-limit',
      });
    });

    test('非法值不遮挡其他合法值', () {
      final result = mapping.metadataArguments({
        'video-target-params/max-luma': '-100',
        'video-out-params/max-cll': '20000',
        'video-params/max-luma': ' 750.5 ',
      });
      expect(result, {
        'systemMapping': true,
        'metadataPeak': 750.5,
        'peakSource': 'video-params/max-luma',
      });
    });

    test('忽略 max-fall 和任意非白名单键', () {
      final result = mapping.metadataArguments({
        'video-target-params/max-fall': '1200',
        'video-out-params/max-fall': '1500',
        'video-params/max-fall': '1800',
        'max-luma': '2000',
        'max-cll': '2000',
        'some-text': 'peak 3000',
        'edrHeadroom': '4.0',
      });
      expect(result, {
        'systemMapping': true,
        'metadataPeak': 10000.0,
        'peakSource': 'pq-limit',
      });
    });

    test('对照路径即使有证据也只返回 systemMapping=false', () {
      final result = const IosHdrMapping(useMpv: true).metadataArguments({
        'video-target-params/max-luma': '600',
        'video-params/max-cll': '9000',
      });
      expect(result, {'systemMapping': false});
      expect(result.containsKey('metadataPeak'), isFalse);
      expect(result.containsKey('peakSource'), isFalse);
    });
  });
}
