import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dv_probe.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dv_fixture.dart';

VideoItem track(
  String codec, {
  String? url = 'https://example.org/video.m4s',
}) => VideoItem(
  id: 126,
  quality: VideoQuality.fromCode(126),
  codecs: codec,
  baseUrl: url,
);

void main() {
  group('readDvEntry profile 5 configuration evidence', () {
    test('accepts an explicit RPU/BL configuration without an EL', () {
      final meta = readDvEntry(initSegment())!;
      expect(meta.isDolbyVision, isTrue);
      expect(meta.dvProfile, 5);
      expect(meta.dvLevel, 6);
      expect(meta.compatibilityId, 0);
      expect(meta.rpuPresentFlag, isTrue);
      expect(meta.elPresentFlag, isFalse);
      expect(meta.blPresentFlag, isTrue);
      expect(meta.hasDvConfigEvidence, isTrue);
      expect(isProfile5MappingCandidate(meta), isTrue);

      // Profile 5 is always an IPT signal, never a compatible base layer.
      expect(meta.baseLayer, DolbyVisionBaseLayer.none);
      expect(meta.hasVerifiedBaseLayer, isFalse);
      expect(baseLayerTransfer(meta), isNull);
    });

    test('a codec string alone is never a mapping candidate', () {
      for (final meta in [
        StreamMetadata.fromCodec('dvhe.05.06'),
        StreamMetadata.fromCodec('dvhe.05.06', compatibilityId: 0),
        StreamMetadata.fromCodec(
          'dvh1.05.06',
          compatibilityId: 0,
          transfer: 16,
        ),
        const StreamMetadata(codec: 'dvhe.05.06', dvProfile: 5, dvLevel: 6),
      ]) {
        expect(meta.hasDvConfigEvidence, isFalse);
        expect(isProfile5MappingCandidate(meta), isFalse);
      }
    });

    test('rejects wrong compatibility, RPU, BL and EL flags', () {
      final configs = [
        readDvEntry(initSegment(compatibility: 1)),
        readDvEntry(initSegment(compatibility: 2)),
        readDvEntry(initSegment(compatibility: 4)),
        readDvEntry(initSegment(rpu: false)),
        readDvEntry(initSegment(bl: false)),
        readDvEntry(initSegment(el: true)),
      ];
      for (final meta in configs) {
        // The configuration is explicit, so it is still evidence, but none of
        // these variants may drive dynamic mapping.
        expect(meta, isNotNull);
        final value = meta!;
        expect(value.hasDvConfigEvidence, isTrue);
        expect(isProfile5MappingCandidate(value), isFalse);
      }
    });

    test('requires profile 5 even when all other flags match', () {
      final p8 = StreamMetadata.fromCodec(
        'dvh1.08.07',
        compatibilityId: 0,
        rpuPresentFlag: true,
        elPresentFlag: false,
        blPresentFlag: true,
      );
      expect(p8.hasDvConfigEvidence, isTrue);
      expect(isProfile5MappingCandidate(p8), isFalse);
    });

    test('profile 5 does not enforce BT.2020 YUV colr or SPS checks', () {
      // Non-BT.2020 colr plus HLG SPS would be rejected for a profile 8 base
      // layer, but profile 5 carries an IPT signal and must not be checked.
      final meta = readDvEntry(
        initSegment(
          transfer: 16,
          primaries: 1,
          matrix: 1,
          sps: hlgSps(),
        ),
      );
      expect(meta, isNotNull);
      expect(meta!.transfer, isNull);
      expect(isProfile5MappingCandidate(meta), isTrue);

      // The same signals are still rejected for a profile 8 compatible layer.
      expect(
        readDvEntry(
          initSegment(
            configProfile: 8,
            compatibility: 1,
            transfer: 16,
            primaries: 1,
            matrix: 1,
            sps: hlgSps(),
          ),
        ),
        isNull,
      );
    });

    test('preserves profile 8.1 and 8.4 base layer behavior', () {
      final p81 = readDvEntry(
        initSegment(configProfile: 8, compatibility: 1, transfer: 16),
      )!;
      expect(p81.isHdr10Compatible, isTrue);
      expect(p81.hasVerifiedBaseLayer, isTrue);
      expect(p81.rpuPresentFlag, isTrue);
      expect(p81.elPresentFlag, isFalse);
      expect(p81.blPresentFlag, isTrue);
      expect(isProfile5MappingCandidate(p81), isFalse);

      final p84 = readDvEntry(
        initSegment(configProfile: 8, compatibility: 4, transfer: 18),
      )!;
      expect(p84.isHlgCompatible, isTrue);
      expect(p84.hasVerifiedBaseLayer, isTrue);
      expect(isProfile5MappingCandidate(p84), isFalse);

      // Profile 8 keeps requiring BL=1 and EL=0 for a compatible base layer.
      expect(
        readDvEntry(
          initSegment(
            configProfile: 8,
            compatibility: 1,
            transfer: 16,
            el: true,
          ),
        ),
        isNull,
      );
      expect(
        readDvEntry(
          initSegment(
            configProfile: 8,
            compatibility: 1,
            transfer: 16,
            bl: false,
          ),
        ),
        isNull,
      );
    });

    test('truncated input never yields a profile 5 candidate', () {
      final bytes = initSegment();
      expect(readDvEntry(Uint8List(0)), isNull);
      expect(
        readDvEntry(Uint8List.fromList([0, 0, 0, 8, ...'moov'.codeUnits])),
        isNull,
      );
      for (var end = 0; end < bytes.length; end++) {
        expect(
          readDvEntry(Uint8List.sublistView(bytes, 0, end)),
          isNull,
          reason: 'prefix of $end bytes',
        );
      }
    });
  });

  group('probeDv profile 5 handling', () {
    test('probes a declared profile 5 initialization segment', () async {
      final result = await probeDv(
        track('dvhe.05.06'),
        fetch: (_, _) async => initSegment(),
      );
      expect(result.attempts, 1);
      expect(result.playbackUri, isNotNull);
      expect(result.status, contains('动态映射'));
      expect(result.metadata?.dvProfile, 5);
      expect(isProfile5MappingCandidate(result.metadata!), isTrue);
    });

    test('an incomplete profile 5 configuration is not a candidate', () async {
      final result = await probeDv(
        track('dvhe.05.06'),
        fetch: (_, _) async => initSegment(rpu: false),
      );
      expect(result.attempts, 1);
      expect(result.status, contains('配置不完整'));
      expect(result.metadata?.dvProfile, 5);
      expect(result.metadata?.hasDvConfigEvidence, isTrue);
      expect(isProfile5MappingCandidate(result.metadata!), isFalse);
    });

    test('rejects a declaration/configuration profile conflict', () async {
      final declared5 = await probeDv(
        track('dvhe.05.06'),
        fetch: (_, _) async =>
            initSegment(configProfile: 8, compatibility: 4, transfer: 18),
      );
      expect(declared5.status, contains('冲突'));
      expect(declared5.playbackUri, isNull);
      expect(declared5.metadata?.dvProfile, 5);
      expect(declared5.metadata?.hasDvConfigEvidence, isFalse);
      expect(isProfile5MappingCandidate(declared5.metadata!), isFalse);

      final declared8 = await probeDv(
        track('dvh1.08.07'),
        fetch: (_, _) async => initSegment(),
      );
      expect(declared8.status, contains('冲突'));
      expect(declared8.metadata?.dvProfile, 8);
      expect(isProfile5MappingCandidate(declared8.metadata!), isFalse);
    });

    test('network failures and truncation never become candidates', () async {
      final item = track('dvhe.05.06');

      final httpFailure = await probeDv(
        item,
        fetch: (_, _) async => throw const HttpException('HTTP 503'),
      );
      expect(httpFailure.status, 'HTTP 503');
      expect(httpFailure.attempts, 1);
      expect(httpFailure.metadata?.dvProfile, 5);
      expect(isProfile5MappingCandidate(httpFailure.metadata!), isFalse);

      final timeout = await probeDv(
        item,
        fetch: (_, _) async => throw TimeoutException('slow'),
      );
      expect(timeout.status, contains('超时'));
      expect(isProfile5MappingCandidate(timeout.metadata!), isFalse);

      final truncated = await probeDv(
        item,
        fetch: (_, _) async => initSegment().sublist(0, 100),
      );
      expect(truncated.status, contains('初始化段'));
      expect(truncated.metadata?.dvProfile, 5);
      expect(isProfile5MappingCandidate(truncated.metadata!), isFalse);
    });

    test('a network failure may fall through to a valid backup', () async {
      final item = track('dvhe.05.06', url: 'https://a.example.org/video.m4s')
        ..backupUrl = ['https://b.example.org/video.m4s'];
      final result = await probeDv(
        item,
        fetch: (uri, _) async {
          if (uri.host.startsWith('a.')) throw const HttpException('HTTP 500');
          return initSegment();
        },
      );
      expect(result.attempts, 2);
      expect(result.playbackUri?.host, 'b.example.org');
      expect(result.status, contains('动态映射'));
      expect(isProfile5MappingCandidate(result.metadata!), isTrue);
    });
  });
}
