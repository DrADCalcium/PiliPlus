import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:PiliPlus/utils/video_utils.dart';

enum WindowsRange {
  auto('自动'),
  hdr('优先 HDR（实验性）'),
  dolby('优先杜比视界兼容层（实验性）'),
  sdr('强制 SDR');

  const WindowsRange(this.label);
  final String label;
}

class WindowsSelection {
  const WindowsSelection(
    this.requested,
    this.video,
    this.native,
    this.reason, {
    this.baseTransfer,
  });
  final String? baseTransfer;
  final int requested;
  final VideoItem video;
  final bool native;
  final String? reason;

  static bool dolby(VideoItem item) =>
      item.id == VideoQuality.dolbyVision.code ||
      VideoDecodeFormatType.tryParse(item.codecs) == VideoDecodeFormatType.DVH1;

  static bool ordinary(VideoItem item) =>
      !dolby(item) &&
      item.id != VideoQuality.hdr.code &&
      item.id != VideoQuality.hdrVivid.code;

  static WindowsSelection? choose({
    required List<VideoItem> tracks,
    required int requested,
    required List<VideoDecodeFormatType> codecs,
    required WindowsRange policy,
    required bool? hdrActive,
    bool manual = false,
    Map<VideoItem, StreamMetadata> verified = const {},
  }) {
    final candidates = tracks
        .where(
          (e) =>
              e.playUrls.isNotEmpty &&
              VideoDecodeFormatType.tryParse(e.codecs) != null,
        )
        .toList();
    if (candidates.isEmpty) return null;
    if (!candidates.any((e) => e.id <= requested) &&
        candidates.any((e) => !ordinary(e))) {
      candidates.removeWhere((e) => !ordinary(e));
      if (candidates.isEmpty) return null;
    }
    final desired = VideoUtils.findTargetVideo(
      candidates,
      requested,
      null,
      null,
      codecs,
    ).$4;
    final prefer = policy == WindowsRange.hdr || policy == WindowsRange.dolby;
    // Keep the unverified compositor opt-in during the Windows preview.
    final native = prefer && hdrActive == true;
    if (ordinary(desired) &&
        !candidates.any((e) => e.id <= requested && !ordinary(e))) {
      return WindowsSelection(requested, desired, false, null);
    }
    final wantsDolby =
        requested == VideoQuality.dolbyVision.code ||
        dolby(desired) ||
        (!manual &&
            policy == WindowsRange.dolby &&
            requested >= VideoQuality.dolbyVision.code);
    final wantsHdr =
        wantsDolby ||
        !ordinary(desired) ||
        (!manual && prefer && requested >= VideoQuality.hdr.code);
    if (!wantsHdr) return WindowsSelection(requested, desired, false, null);

    VideoItem? pick(bool Function(VideoItem) filter) {
      final matching = candidates
          .where((e) => e.id <= requested && filter(e))
          .toList();
      return matching.isEmpty
          ? null
          : VideoUtils.findTargetVideo(
              matching,
              requested,
              null,
              null,
              codecs,
            ).$4;
    }

    if (native &&
        wantsDolby &&
        (policy == WindowsRange.dolby ||
            manual ||
            requested == VideoQuality.dolbyVision.code)) {
      final dv = pick(
        (e) =>
            dolby(e) &&
            verified[e]?.hasVerifiedBaseLayer == true &&
            !StreamMetadata.fromCodec(e.codecs).isDolbyVisionProfile5,
      );
      if (dv != null) {
        final base = verified[dv]!.isHlgCompatible ? 'HLG' : 'HDR10';
        return WindowsSelection(
          requested,
          dv,
          true,
          '使用杜比视界 $base 兼容层，未应用动态元数据',
          baseTransfer: verified[dv]!.isHlgCompatible ? 'hlg' : 'pq',
        );
      }
    }
    if (native || (policy == WindowsRange.auto && hdrActive == true)) {
      final hdr = pick((e) => e.id == VideoQuality.hdr.code && !dolby(e));
      if (hdr != null) {
        return WindowsSelection(
          requested,
          hdr,
          native,
          wantsDolby
              ? '杜比视界兼容性未确认，改用独立 HDR 轨道'
              : native
              ? null
              : '自动模式使用兼容纹理，原生 HDR 需选择实验模式',
        );
      }
    }
    final sdr = pick(ordinary);
    if (sdr == null) return null;
    return WindowsSelection(requested, sdr, false, switch (policy) {
      WindowsRange.sdr => '已强制 SDR',
      _ when hdrActive != true => '当前屏幕未确认已开启 HDR',
      _ => '没有可安全播放的 HDR 轨道',
    });
  }
}
