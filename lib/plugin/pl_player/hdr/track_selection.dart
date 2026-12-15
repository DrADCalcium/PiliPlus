import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dynamic_range_mode.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:PiliPlus/utils/video_utils.dart';

class TrackSelection {
  const TrackSelection(
    this.requested,
    this.video, {
    this.metadata,
    this.capabilities,
    this.diagnostics = const [],
  });
  final List<String> diagnostics;
  final StreamMetadata? metadata;

  /// The capability snapshot used to choose this track. Opening reuses it so
  /// PlaybackPolicy cannot select under one set and open under another.
  final PlaybackCapabilities? capabilities;
  DolbyPlayback? get dolbyMode => verifiedMode(video, metadata);
  final int requested;
  final VideoItem video;
  bool get requiresHdrOutput => dolbyMode != null || !ordinary(video);

  static bool dolby(VideoItem item) =>
      item.id == VideoQuality.dolbyVision.code ||
      VideoDecodeFormatType.tryParse(item.codecs) == VideoDecodeFormatType.DVH1;

  static DolbyPlayback? verifiedMode(VideoItem item, StreamMetadata? meta) {
    if (!dolby(item) || meta == null) return null;
    final declared = StreamMetadata.fromCodec(item.codecs).dvProfile;
    if (declared != null && declared != meta.dvProfile) return null;
    // The configuration record only proves what the stream declares. Actual
    // frame reshaping and output are confirmed separately by the output layer.
    return DolbyPlayback.fromMetadata(meta);
  }

  static bool ordinary(VideoItem item) =>
      !dolby(item) &&
      item.id != VideoQuality.hdr.code &&
      item.id != VideoQuality.hdrVivid.code;

  static bool tryDolby(int requested, {required bool manual}) =>
      requested == VideoQuality.dolbyVision.code ||
      (!manual && requested > VideoQuality.dolbyVision.code);

  // Output capability is deliberately separate from DASH quality. A move
  // between screens must never rerun this selection or replace the URL.
  static TrackSelection? choose({
    required List<VideoItem> tracks,
    required int requested,
    required List<VideoDecodeFormatType> codecs,
    bool manual = false,
    bool allowDolby = true,
    Map<VideoItem, StreamMetadata> verified = const {},
    List<String> diagnostics = const [],
    bool Function(TrackSelection)? canPlay,
    PlaybackCapabilities? capabilities,
    DynamicRangeMode rangeMode = DynamicRangeMode.auto,
  }) {
    TrackSelection result(VideoItem video) => TrackSelection(
      requested,
      video,
      metadata: verified[video],
      capabilities: capabilities,
      diagnostics: diagnostics,
    );

    final sdrOnly = rangeMode == DynamicRangeMode.forceSdr;
    final allowDv = allowDolby && !sdrOnly;
    final usable = tracks
        .where(
          (e) =>
              e.playUrls.isNotEmpty &&
              VideoDecodeFormatType.tryParse(e.codecs) != null,
        )
        .toList();
    final eligible = usable.where((e) => e.id <= requested).toList();
    VideoItem? pick(bool Function(VideoItem) test) {
      final matching = eligible
          .where((e) => test(e) && (canPlay == null || canPlay(result(e))))
          .toList();
      if (matching.isEmpty) return null;
      return VideoUtils.findTargetVideo(
        matching,
        requested,
        null,
        null,
        codecs,
      ).$4;
    }

    bool isHdr(VideoItem e) => e.id == VideoQuality.hdr.code && !dolby(e);
    bool isVerifiedDv(VideoItem e) => verifiedMode(e, verified[e]) != null;

    if (manual) {
      // 手动选择必须精确命中，不因动态范围偏好静默换档。
      if (sdrOnly) {
        final exact = pick((e) => ordinary(e) && e.id == requested);
        return exact == null ? null : result(exact);
      }
      final exact = pick((e) => ordinary(e) && e.id == requested);
      if (exact != null) return result(exact);
      if (allowDv && tryDolby(requested, manual: true)) {
        final dv = pick((e) => e.id == requested && isVerifiedDv(e));
        if (dv != null) return result(dv);
      }
      if (requested == VideoQuality.hdr.code) {
        final hdr = pick((e) => e.id == requested && isHdr(e));
        if (hdr != null) return result(hdr);
      }
      return null;
    }

    if (sdrOnly) {
      final standard = pick(ordinary);
      return standard == null ? null : result(standard);
    }

    if (rangeMode == DynamicRangeMode.preferHdr) {
      final preferred = pick(isHdr);
      if (preferred != null) return result(preferred);
    }
    if (rangeMode == DynamicRangeMode.preferDolbyVision) {
      if (allowDv && tryDolby(requested, manual: false)) {
        final dv = pick(isVerifiedDv);
        if (dv != null) return result(dv);
      }
      final preferred = pick(isHdr);
      if (preferred != null) return result(preferred);
      final standard = pick(ordinary);
      if (standard != null) return result(standard);
      return null;
    }

    // 自动（以及优先 HDR 没有独立 HDR 时的回退）：普通精确档位优先。
    final exact = pick((e) => ordinary(e) && e.id == requested);
    if (exact != null) return result(exact);
    if (allowDv && tryDolby(requested, manual: false)) {
      final dv = pick(isVerifiedDv);
      if (dv != null) {
        return result(dv);
      }
    }
    final hdr = pick(isHdr);
    if (hdr != null) return result(hdr);
    final standard = pick(ordinary);
    if (standard != null) return result(standard);
    if (eligible.isEmpty && canPlay == null) {
      // Preserve the old nearest-quality rule only for unconstrained callers.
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
