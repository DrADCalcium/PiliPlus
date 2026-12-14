import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:flutter_test/flutter_test.dart';

PlayUrlModel _playUrlWithDash(Map<String, dynamic> video) =>
    PlayUrlModel.fromJson({
      'dash': {
        'duration': 1000,
        'video': [video],
        'audio': <dynamic>[],
      },
    });

void main() {
  group('VideoDecodeFormatType.tryParse', () {
    test('returns null for missing, empty and unknown codecs', () {
      expect(VideoDecodeFormatType.tryParse(null), isNull);
      expect(VideoDecodeFormatType.tryParse(''), isNull);
      expect(VideoDecodeFormatType.tryParse('   '), isNull);
      expect(VideoDecodeFormatType.tryParse('vp09.00.10.08'), isNull);
      expect(VideoDecodeFormatType.tryParse('unknown'), isNull);
    });

    test('parses Dolby Vision dvh1 and dvhe', () {
      expect(
        VideoDecodeFormatType.tryParse('dvh1.05.06'),
        VideoDecodeFormatType.DVH1,
      );
      expect(
        VideoDecodeFormatType.tryParse('dvhe.08.07'),
        VideoDecodeFormatType.DVH1,
      );
      expect(
        VideoDecodeFormatType.tryParse('dvhe'),
        VideoDecodeFormatType.DVH1,
      );
    });

    test('is case-insensitive and trims whitespace', () {
      expect(
        VideoDecodeFormatType.tryParse(' DVHE.08.07 '),
        VideoDecodeFormatType.DVH1,
      );
      expect(
        VideoDecodeFormatType.tryParse('DvH1.05.06'),
        VideoDecodeFormatType.DVH1,
      );
      expect(
        VideoDecodeFormatType.tryParse('HEV1.1.6.L120.90'),
        VideoDecodeFormatType.HEVC,
      );
    });

    test('parses the other supported codecs', () {
      expect(
        VideoDecodeFormatType.tryParse('hev1.1.6.L120.90'),
        VideoDecodeFormatType.HEVC,
      );
      expect(
        VideoDecodeFormatType.tryParse('hvc1.2.4.L120.90'),
        VideoDecodeFormatType.HEVC,
      );
      expect(
        VideoDecodeFormatType.tryParse('av01.0.08M.08'),
        VideoDecodeFormatType.AV1,
      );
      expect(
        VideoDecodeFormatType.tryParse('avc1.640028'),
        VideoDecodeFormatType.AVC,
      );
    });

    test('fromString stays compatible and still throws on unknown input', () {
      expect(
        VideoDecodeFormatType.fromString('dvhe.08.07'),
        VideoDecodeFormatType.DVH1,
      );
      expect(
        () => VideoDecodeFormatType.fromString('vp09'),
        throwsStateError,
      );
    });
  });

  group('StreamMetadata.fromCodec', () {
    test('handles missing and unknown codecs without throwing', () {
      for (final codec in <String?>[null, '', '   ', 'vp09', 'unknown']) {
        final metadata = StreamMetadata.fromCodec(codec);
        expect(metadata.isDolbyVision, isFalse);
        expect(metadata.dvProfile, isNull);
        expect(metadata.dvLevel, isNull);
        expect(metadata.baseLayer, DolbyVisionBaseLayer.none);
        expect(metadata.isHdr10Compatible, isFalse);
        expect(metadata.isHlgCompatible, isFalse);
        expect(metadata.dolbyVisionProfileLabel, isNull);
      }
    });

    test('parses Dolby Vision profile and level from dvhe', () {
      final metadata = StreamMetadata.fromCodec('dvhe.08.07');
      expect(metadata.isDolbyVision, isTrue);
      expect(metadata.format, VideoDecodeFormatType.DVH1);
      expect(metadata.dvProfile, 8);
      expect(metadata.profile, 8);
      expect(metadata.dvLevel, 7);
      expect(metadata.level, 7);
    });

    test('parses profile and level case-insensitively', () {
      final metadata = StreamMetadata.fromCodec(' DVH1.05.06 ');
      expect(metadata.isDolbyVision, isTrue);
      expect(metadata.dvProfile, 5);
      expect(metadata.dvLevel, 6);
      expect(metadata.isDolbyVisionProfile5, isTrue);
    });

    test('does not claim a base layer from .08.07 alone', () {
      final metadata = StreamMetadata.fromCodec('dvh1.08.07');
      expect(metadata.baseLayer, DolbyVisionBaseLayer.unknown);
      expect(metadata.hasVerifiedBaseLayer, isFalse);
      expect(metadata.isHdr10Compatible, isFalse);
      expect(metadata.isHlgCompatible, isFalse);
      expect(metadata.dolbyVisionProfileLabel, '8');
    });

    test('identifies profile 8.1 as an HDR10 compatible base layer', () {
      final metadata = StreamMetadata.fromCodec(
        'dvhe.08.07',
        compatibilityId: 1,
        transfer: 16,
      );
      expect(metadata.baseLayer, DolbyVisionBaseLayer.hdr10);
      expect(metadata.hasVerifiedBaseLayer, isTrue);
      expect(metadata.isHdr10Compatible, isTrue);
      expect(metadata.isHlgCompatible, isFalse);
      expect(metadata.transferFunction, HdrTransferFunction.pq);
      expect(metadata.isPq, isTrue);
      expect(metadata.isHlg, isFalse);
      expect(
        metadata.compatibility,
        DolbyVisionCompatibility.hdr10,
      );
      expect(metadata.dolbyVisionProfileLabel, '8.1');
    });

    test('identifies profile 8.4 as an HLG compatible base layer', () {
      final metadata = StreamMetadata.fromCodec(
        'dvh1.08.07',
        compatibilityId: 4,
        transfer: 18,
      );
      expect(metadata.baseLayer, DolbyVisionBaseLayer.hlg);
      expect(metadata.hasVerifiedBaseLayer, isTrue);
      expect(metadata.isHdr10Compatible, isFalse);
      expect(metadata.isHlgCompatible, isTrue);
      expect(metadata.transferFunction, HdrTransferFunction.hlg);
      expect(metadata.isPq, isFalse);
      expect(metadata.isHlg, isTrue);
      expect(metadata.dolbyVisionProfileLabel, '8.4');
    });

    test('same profile 8 codec with different compatibility ids', () {
      final hdr10 = StreamMetadata.fromCodec(
        'dvh1.08.07',
        compatibilityId: 1,
        transfer: 16,
      );
      final hlg = StreamMetadata.fromCodec(
        'dvh1.08.07',
        compatibilityId: 4,
        transfer: 18,
      );
      expect(hdr10.isHdr10Compatible, isTrue);
      expect(hlg.isHdr10Compatible, isFalse);
      expect(hlg.isHlgCompatible, isTrue);
      expect(hdr10.dolbyVisionProfileLabel, '8.1');
      expect(hlg.dolbyVisionProfileLabel, '8.4');
    });

    test('does not treat profile 5 as a compatible base layer', () {
      for (final transfer in <int?>[16, 18, null]) {
        final metadata = StreamMetadata.fromCodec(
          'dvh1.05.06',
          compatibilityId: 1,
          transfer: transfer,
        );
        expect(metadata.isDolbyVisionProfile5, isTrue);
        expect(metadata.baseLayer, DolbyVisionBaseLayer.none);
        expect(metadata.hasVerifiedBaseLayer, isFalse);
        expect(metadata.isHdr10Compatible, isFalse);
        expect(metadata.isHlgCompatible, isFalse);
        expect(metadata.dolbyVisionProfileLabel, '5');
      }
    });

    test('requires transfer evidence to verify the base layer', () {
      final compatibilityOnly = StreamMetadata.fromCodec(
        'dvhe.08.07',
        compatibilityId: 1,
      );
      expect(compatibilityOnly.compatibilityId, 1);
      expect(compatibilityOnly.baseLayer, DolbyVisionBaseLayer.unknown);
      expect(compatibilityOnly.isHdr10Compatible, isFalse);
    });

    test('transfer alone does not identify a compatible base layer', () {
      for (final transfer in [16, 18]) {
        final metadata = StreamMetadata.fromCodec(
          'dvhe.08.07',
          transfer: transfer,
        );
        expect(metadata.hasVerifiedBaseLayer, isFalse);
        expect(metadata.dolbyVisionProfileLabel, '8');
      }
    });

    test('rejects conflicting compatibility and transfer evidence', () {
      final hdr10IdWithHlg = StreamMetadata.fromCodec(
        'dvhe.08.07',
        compatibilityId: 1,
        transfer: 18,
      );
      expect(hdr10IdWithHlg.baseLayer, DolbyVisionBaseLayer.unknown);
      expect(hdr10IdWithHlg.isHdr10Compatible, isFalse);
      expect(hdr10IdWithHlg.isHlgCompatible, isFalse);

      final hlgIdWithPq = StreamMetadata.fromCodec(
        'dvhe.08.07',
        compatibilityId: 4,
        transfer: 16,
      );
      expect(hlgIdWithPq.baseLayer, DolbyVisionBaseLayer.unknown);
      expect(hlgIdWithPq.hasVerifiedBaseLayer, isFalse);
    });

    test('respects an explicit no-compatibility signal', () {
      final metadata = StreamMetadata.fromCodec(
        'dvhe.08.07',
        compatibilityId: 0,
        transfer: 16,
      );
      expect(metadata.compatibility, DolbyVisionCompatibility.none);
      expect(metadata.baseLayer, DolbyVisionBaseLayer.none);
      expect(metadata.hasVerifiedBaseLayer, isFalse);
    });

    test('identifies an SDR compatible base layer without HDR upgrade', () {
      final metadata = StreamMetadata.fromCodec(
        'dvhe.08.07',
        compatibilityId: 2,
        transfer: 1,
      );
      expect(metadata.baseLayer, DolbyVisionBaseLayer.sdr);
      expect(metadata.compatibility, DolbyVisionCompatibility.sdr);
      expect(metadata.transferFunction, HdrTransferFunction.sdr);
      expect(metadata.hasVerifiedBaseLayer, isFalse);
      expect(metadata.dolbyVisionProfileLabel, '8.2');
    });

    test('does not upgrade other Dolby Vision profiles automatically', () {
      final profile7 = StreamMetadata.fromCodec(
        'dvhe.07.06',
        compatibilityId: 1,
        transfer: 16,
      );
      expect(profile7.dvProfile, 7);
      expect(profile7.dvLevel, 6);
      expect(profile7.baseLayer, DolbyVisionBaseLayer.unknown);
      expect(profile7.isHdr10Compatible, isFalse);
      expect(profile7.dolbyVisionProfileLabel, '7');
    });

    test('handles a Dolby Vision codec without profile or level', () {
      final metadata = StreamMetadata.fromCodec('dvhe');
      expect(metadata.isDolbyVision, isTrue);
      expect(metadata.dvProfile, isNull);
      expect(metadata.dvLevel, isNull);
      expect(metadata.baseLayer, DolbyVisionBaseLayer.unknown);
      expect(metadata.dolbyVisionProfileLabel, isNull);
    });

    test('keeps transfer metadata for non-DV codecs', () {
      final metadata = StreamMetadata.fromCodec(
        'hev1.1.6.L120.90',
        transfer: 16,
      );
      expect(metadata.isDolbyVision, isFalse);
      expect(metadata.dvProfile, isNull);
      expect(metadata.transferFunction, HdrTransferFunction.pq);
      expect(metadata.isPq, isTrue);
      expect(metadata.baseLayer, DolbyVisionBaseLayer.none);
    });
  });

  group('DASH initialization and backup metadata', () {
    test('keeps DASH initialization, index range and backups', () {
      final playUrl = _playUrlWithDash({
        'id': 126,
        'base_url': 'https://example.com/video.m4s',
        'backup_url': [
          'https://backup1.example.com/video.m4s',
          'https://backup2.example.com/video.m4s',
        ],
        'codecs': 'dvhe.08.07',
        'segment_base': {
          'initialization': '0-999',
          'index_range': '1000-1999',
        },
      });
      final video = playUrl.dash!.video!.single;
      expect(video.codecs, 'dvhe.08.07');
      expect(video.initialization, '0-999');
      expect(video.indexRange, '1000-1999');
      expect(video.hasBackupUrl, isTrue);
      expect(video.backupUrl, hasLength(2));
      expect(video.playUrls, [
        'https://example.com/video.m4s',
        'https://backup1.example.com/video.m4s',
        'https://backup2.example.com/video.m4s',
      ]);
    });

    test('accepts camelCase segmentBase/indexRange and backupUrl', () {
      final playUrl = _playUrlWithDash({
        'id': 126,
        'baseUrl': 'https://example.com/video.m4s',
        'backupUrl': ['https://backup.example.com/video.m4s'],
        'codecs': 'dvh1.05.06',
        'segmentBase': {
          'initialization': '0-999',
          'indexRange': '1000-1999',
        },
      });
      final video = playUrl.dash!.video!.single;
      expect(video.initialization, '0-999');
      expect(video.indexRange, '1000-1999');
      expect(video.hasBackupUrl, isTrue);
    });

    test('returns null and false when DASH segment metadata is absent', () {
      final playUrl = _playUrlWithDash({
        'id': 80,
        'base_url': 'https://example.com/video.m4s',
        'codecs': 'avc1.640028',
      });
      final video = playUrl.dash!.video!.single;
      expect(video.initialization, isNull);
      expect(video.indexRange, isNull);
      expect(video.hasBackupUrl, isFalse);
      expect(video.playUrls, ['https://example.com/video.m4s']);
    });
  });
}
