import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dv_probe.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/system_tracks.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dv_fixture.dart' as fixture;

VideoItem track(
  int id,
  String codec, {
  String? url = 'https://example.org/video',
}) => VideoItem(
  id: id,
  quality: VideoQuality.fromCode(id),
  codecs: codec,
  baseUrl: url,
);

Uint8List initSegment(
  int profile,
  int compatibility,
  int? transfer, {
  List<int>? sps,
}) => fixture.initSegment(
  configProfile: profile,
  compatibility: compatibility,
  transfer: transfer,
  sps: sps,
);

void main() {
  final sdr = track(80, 'avc1.1');
  final hdr = track(125, 'hev1.2');
  final p5 = track(126, 'dvhe.05.06');
  final p8 = track(126, 'dvh1.08.07');
  TrackSelection? choose(
    List<VideoItem> tracks, {
    int q = 126,
    bool manual = false,
    Map<VideoItem, StreamMetadata> evidence = const {},
  }) => TrackSelection.choose(
    tracks: tracks,
    requested: q,
    codecs: [.HEVC, .AVC],
    manual: manual,
    verified: evidence,
  );

  test('Windows keeps D3D11 for HDR and texture for SDR, audio and live', () {
    const caps = PlaybackCapabilities.windowsDesktop;
    final selected = choose([hdr, sdr])!;
    final route = PlaybackPolicy.candidates(selected, caps).single;
    expect(route.track, same(selected));
    expect(route.engine, PlaybackEngine.mpv);
    expect(route.output, VideoOutputKind.windowsD3d11);
    for (final routes in [
      PlaybackPolicy.candidates(choose([sdr]), caps),
      PlaybackPolicy.candidates(selected, caps, audioOnly: true),
      PlaybackPolicy.candidates(selected, caps, live: true),
      PlaybackPolicy.candidates(null, caps),
    ]) {
      expect(routes.single.output, VideoOutputKind.texture);
    }
  });

  test('Windows retains provisional Profile 8 behind its output checks', () {
    final meta = readDvEntry(initSegment(8, 4, null))!;
    final selected = choose([p8], evidence: {p8: meta})!;
    final route = PlaybackPolicy.candidates(
      selected,
      PlaybackCapabilities.windowsDesktop,
    ).single;
    expect(route.output, VideoOutputKind.windowsD3d11);
    expect(route.dolbyMode, DolbyPlayback.profile84);
    expect(route.track!.metadata, same(meta));
    expect(
      PlaybackPolicy.candidates(
        selected,
        const PlaybackCapabilities(
          iosMajor: 16,
          edrAvailable: true,
          hlg: true,
        ),
      ),
      isEmpty,
    );
  });

  test(
    'capability filtering preserves manual quality and automatic limits',
    () {
      final meta = readDvEntry(initSegment(5, 0, null))!;
      TrackSelection? select(
        PlaybackCapabilities caps, {
        bool manual = false,
        int requested = 126,
      }) => TrackSelection.choose(
        tracks: [p5, hdr, sdr],
        requested: requested,
        manual: manual,
        codecs: [.HEVC, .AVC],
        verified: {p5: meta},
        canPlay: (track) => caps.iosMajor != null
            ? SystemTracks.canProbe(track, caps)
            : PlaybackPolicy.candidates(track, caps).isNotEmpty,
      );
      const apple = PlaybackCapabilities(
        iosMajor: 16,
        avPlayerEligible: true,
        pq: true,
      );
      expect(select(apple)?.video, hdr);
      expect(select(apple, manual: true), isNull);
      expect(select(PlaybackCapabilities.texture)?.video, sdr);
      expect(select(PlaybackCapabilities.texture, requested: 64), isNull);
      expect(select(PlaybackCapabilities.windowsDesktop)?.video, p5);
    },
  );

  test('menu-only quality and unsupported codecs cannot win', () {
    final list = [track(125, 'unknown'), sdr, track(80, 'hvc1')];
    final result = VideoUtils.findTargetVideo(
      list,
      126,
      [126, 125, 80],
      [],
      [.HEVC],
    );
    expect(result.$1, 80);
    expect(result.$3, VideoDecodeFormatType.HEVC);
    expect(result.$4, list.last);
    list.merge([hdr, hdr]);
    expect(choose(list)?.video, hdr);
    expect(list.where((e) => e == hdr), hasLength(1));
  });

  test('no candidate when URL, codec or track unavailable', () {
    expect(choose([]), isNull);
    expect(choose([track(80, 'avc1', url: null), track(80, '')]), isNull);
    expect(choose([p5]), isNull);
    expect(choose([p5, hdr], q: 80), isNull);
    expect(choose([sdr], q: 127)?.video, sdr);
  });

  test('quality selection is independent of the output monitor', () {
    final tracks = [p5, hdr, sdr];
    final meta = readDvEntry(initSegment(5, 0, null))!;
    final evidence = {p5: meta};
    for (final manual in [true, false]) {
      final mapping = choose(tracks, manual: manual, evidence: evidence)!;
      expect(mapping.video, p5);
      expect(mapping.requiresHdrOutput, isTrue);
      expect(mapping.dolbyMode, DolbyPlayback.profile5);
      expect(mapping.dolbyMode!.baseFallback, isNull);
      expect(choose(tracks, manual: manual, q: 125)?.video, hdr);
      expect(choose(tracks, manual: manual, q: 80)?.video, sdr);
    }
    expect(choose([p8, hdr], evidence: {p8: meta})?.video, hdr);
  });

  test('manual quality never silently substitutes a different source', () {
    expect(choose([p5, hdr, sdr], manual: true), isNull);
    expect(choose([p8, hdr, sdr], manual: true), isNull);
    expect(choose([sdr], manual: true, q: 125), isNull);
    expect(choose([hdr, sdr], manual: true, q: 127), isNull);
    expect(choose([sdr, p5, hdr])?.video, hdr);
    expect(choose([p8, hdr, sdr])?.video, hdr);
    expect(choose([p5, sdr])?.video, sdr);
  });

  test('only verified Profile 8 can switch to its own base layer', () {
    for (final (id, tr, mapped, base) in [
      (1, 16, DolbyPlayback.profile81, DolbyPlayback.hdr10),
      (4, 18, DolbyPlayback.profile84, DolbyPlayback.hlg),
    ]) {
      expect(mapped.baseFallback, base);
      expect(base.baseFallback, isNull);
      final bytes = fixture.initSegment(
        configProfile: 8,
        compatibility: id,
        transfer: tr,
        rpu: false,
      );
      expect(DolbyPlayback.fromMetadata(readDvEntry(bytes)), base);
    }
  });

  test('HLG SPS without colr, and conflicting or absent signals', () {
    final sps = fixture.hlgSps();
    final meta = readDvEntry(initSegment(8, 4, null, sps: sps))!;
    expect(meta.isHlgCompatible, isTrue);
    expect(readDvEntry(initSegment(8, 4, 16, sps: sps)), isNull);
    final pending = readDvEntry(initSegment(8, 4, null))!;
    expect(pending.hasVerifiedBaseLayer, isFalse);
    expect(baseLayerTransfer(pending), 'hlg');
    expect(baseLayerTransfer(readDvEntry(initSegment(8, 4, 16))!), isNull);
    expect(baseLayerTransfer(readDvEntry(initSegment(5, 4, null))!), isNull);
    expect(baseLayerTransfer(StreamMetadata.fromCodec('dvhe.08.07')), isNull);
  });

  test(
    'bounded prefix reads, PascalCase DASH ranges, redirect restrictions',
    () async {
      final video = VideoItem.fromJson({
        'id': 126,
        'SegmentBase': {'Initialization': '0-818', 'IndexRange': '819-980'},
      }, null);
      expect(dvPrefixLength(video), 819);
      video.segmentBase = {'index_range': '819-980'};
      expect(dvPrefixLength(video), 819);
      video.segmentBase = null;
      expect(dvPrefixLength(video), 256 * 1024);
      expect(
        await readDvPrefix(
          Stream.fromIterable([
            [1, 2],
            [3, 4],
            [5],
          ]),
          3,
        ),
        [1, 2, 3],
      );
      final from = Uri.parse('https://a.bilivideo.com');
      expect(
        allowDvRedirect(from, Uri.parse('https://b.bilivideo.com/media')),
        isTrue,
      );
      for (final url in [
        'http://a.bilivideo.com',
        'https://bilivideo.com.example.org',
        'https://127.0.0.1',
        'https://a.bilivideo.com:1234/',
      ]) {
        expect(allowDvRedirect(from, Uri.parse(url)), isFalse);
      }
    },
  );

  test('probe retries a backup and never includes signed addresses', () async {
    final item = track(126, 'hvc1.2', url: 'https://a.example.org/?secret=1')
      ..backupUrl = ['https://b.example.org/?secret=2'];
    final result = await probeDv(
      item,
      fetch: (uri, length) async {
        if (uri.host.startsWith('a.')) throw HttpException(uri.toString());
        return initSegment(8, 4, 18);
      },
    );
    expect(result.metadata?.isHlgCompatible, isTrue);
    expect(result.attempts, 2);
    expect(result.playbackUri?.host, 'b.example.org');
    expect(result.report, isNot(contains('secret')));
    final blocked = await probeDv(
      p5,
      fetch: (_, _) async => throw StateError('unexpected'),
    );
    expect(blocked.attempts, 1);
    expect(DolbyPlayback.fromMetadata(blocked.metadata), isNull);
    expect(blocked.report, contains('Profile 5'));
  });

  test('manual and network ceilings override output preferences', () {
    expect(choose([p5, hdr, sdr], q: 80)?.video, sdr);
    final ultra = track(127, 'av01');
    expect(choose([ultra, hdr, sdr], q: 127, manual: true)?.video, ultra);
    expect(choose([ultra, hdr, sdr], q: 127)?.video, ultra);
  });

  test(
    'MP4 initialization verifies matching compatibility and transfer only',
    () {
      for (final (id, transfer) in [(1, 16), (4, 18)]) {
        final bytes = initSegment(8, id, transfer);
        final meta = readDvEntry(bytes)!;
        expect(meta.hasVerifiedBaseLayer, isTrue);
        final result = choose([p8, hdr], evidence: {p8: meta});
        expect(result?.video, p8);
        expect(
          result?.dolbyMode,
          id == 1 ? DolbyPlayback.profile81 : DolbyPlayback.profile84,
        );
        expect(choose([p5, hdr], evidence: {p5: meta})?.video, hdr);
        for (var i = 0; i < bytes.length; i++) {
          expect(readDvEntry(Uint8List.sublistView(bytes, 0, i)), isNull);
        }
      }
      expect(readDvEntry(initSegment(8, 1, 18))?.hasVerifiedBaseLayer, isFalse);
      expect(readDvEntry(initSegment(5, 1, 16))?.hasVerifiedBaseLayer, isFalse);
    },
  );
}
