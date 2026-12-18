import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dv_probe.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:PiliPlus/utils/video_utils.dart';

/// Dynamic modes retain the RPU. Profile 8 can also use its own base
/// layer when reshaping cannot be confirmed, without changing DASH tracks.
enum DolbyPlayback {
  profile5('pq', '杜比视界 Profile 5'),
  profile81('pq', '杜比视界 8.1'),
  profile84('hlg', '杜比视界 8.4'),
  hdr10('pq', '杜比视界 8.1 · HDR10 兼容层'),
  hlg('hlg', '杜比视界 8.4 · HLG 兼容层');

  const DolbyPlayback(this.transfer, this.label);
  final String transfer;
  final String label;
  bool get useBaseLayer => this == hdr10 || this == hlg;
  DolbyPlayback? get baseFallback => switch (this) {
    profile81 => hdr10,
    profile84 => hlg,
    _ => null,
  };

  static DolbyPlayback? fromMetadata(StreamMetadata? meta) {
    if (meta == null) return null;
    if (isProfile5MappingCandidate(meta)) return profile5;
    final map =
        meta.rpuPresentFlag == true &&
        meta.blPresentFlag == true &&
        meta.elPresentFlag == false;
    return switch (baseLayerTransfer(meta)) {
      'pq' => map ? profile81 : hdr10,
      'hlg' => map ? profile84 : hlg,
      _ => null,
    };
  }
}

class WindowsSelection {
  const WindowsSelection(
    this.requested,
    this.video,
    this.native, {
    this.dolbyMode,
    this.diagnostics = const [],
  });
  final List<String> diagnostics;
  final DolbyPlayback? dolbyMode;
  final int requested;
  final VideoItem video;
  final bool native;

  static bool dolby(VideoItem item) =>
      item.id == VideoQuality.dolbyVision.code ||
      VideoDecodeFormatType.tryParse(item.codecs) == VideoDecodeFormatType.DVH1;

  static bool ordinary(VideoItem item) =>
      !dolby(item) &&
      item.id != VideoQuality.hdr.code &&
      item.id != VideoQuality.hdrVivid.code;

  static bool tryDolby(int requested, {required bool manual}) =>
      requested == VideoQuality.dolbyVision.code ||
      (!manual && requested > VideoQuality.dolbyVision.code);

  // Output capability is deliberately separate from DASH quality. A move
  // between screens must never rerun this selection or replace the URL.
  static WindowsSelection? choose({
    required List<VideoItem> tracks,
    required int requested,
    required List<VideoDecodeFormatType> codecs,
    bool manual = false,
    Map<VideoItem, StreamMetadata> verified = const {},
    List<String> diagnostics = const [],
  }) {
    final usable = tracks
        .where(
          (e) =>
              e.playUrls.isNotEmpty &&
              VideoDecodeFormatType.tryParse(e.codecs) != null,
        )
        .toList();
    final eligible = usable.where((e) => e.id <= requested).toList();
    VideoItem? pick(bool Function(VideoItem) test) {
      final matching = eligible.where(test).toList();
      if (matching.isEmpty) return null;
      return VideoUtils.findTargetVideo(
        matching,
        requested,
        null,
        null,
        codecs,
      ).$4;
    }

    WindowsSelection result(VideoItem video, {DolbyPlayback? mode}) =>
        WindowsSelection(
          requested,
          video,
          !ordinary(video),
          dolbyMode: mode,
          diagnostics: diagnostics,
        );
    final exact = pick((e) => ordinary(e) && e.id == requested);
    if (exact != null) return result(exact);
    if (tryDolby(requested, manual: manual)) {
      final dv = pick((e) {
        if (!dolby(e)) return false;
        final meta = verified[e];
        if (DolbyPlayback.fromMetadata(meta) == null) return false;
        final declared = StreamMetadata.fromCodec(e.codecs).dvProfile;
        return declared == null || declared == meta?.dvProfile;
      });
      if (dv != null) {
        return result(dv, mode: DolbyPlayback.fromMetadata(verified[dv]));
      }
      if (manual) return null;
    }
    final hdr = pick((e) => e.id == VideoQuality.hdr.code && !dolby(e));
    if (hdr != null && (!manual || requested == hdr.id)) return result(hdr);
    if (manual) return null;
    final standard = pick(ordinary);
    if (standard != null) return result(standard);
    if (eligible.isEmpty) {
      final available = usable.where(ordinary).toList();
      if (available.isNotEmpty) {
        return result(
          VideoUtils.findTargetVideo(
            available,
            requested,
            null,
            null,
            codecs,
          ).$4,
        );
      }
    }
    return null;
  }
}
