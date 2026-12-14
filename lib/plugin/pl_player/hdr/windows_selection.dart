import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dv_probe.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';
import 'package:PiliPlus/utils/video_utils.dart';

enum WindowsRange {
  auto('自动'),
  hdr('优先 HDR'),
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
    this.diagnostics = const [],
  });
  final List<String> diagnostics;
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

  static bool tryDolby(
    WindowsRange policy,
    int requested, {
    required bool manual,
  }) {
    if (policy == WindowsRange.sdr) return false;
    if (manual) return requested == VideoQuality.dolbyVision.code;
    return policy == WindowsRange.dolby &&
            requested >= VideoQuality.dolbyVision.code ||
        policy == WindowsRange.auto &&
            requested == VideoQuality.dolbyVision.code;
  }

  static WindowsSelection? choose({
    required List<VideoItem> tracks,
    required int requested,
    required List<VideoDecodeFormatType> codecs,
    required WindowsRange policy,
    required bool? hdrActive,
    bool manual = false,
    Map<VideoItem, StreamMetadata> verified = const {},
    WindowsSelection? failed,
    String? failure,
    List<String> diagnostics = const [],
    String? dvRejection,
  }) {
    // A failure consumes one entire output route. Never retry an equivalent
    // codec or re-enter the DV probe while falling back.
    if (failed != null && !failed.native) return null;
    final retryHdr = failed?.baseTransfer != null;
    final candidates = tracks
        .where(
          (e) =>
              (failed == null ||
                  ordinary(e) ||
                  (retryHdr && e.id == VideoQuality.hdr.code && !dolby(e))) &&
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
    WindowsSelection finish(
      VideoItem item,
      bool native,
      String? reason, {
      String? baseTransfer,
    }) {
      final fallback = failure == null
          ? reason
          : '$failure，改用${native ? "独立 HDR" : "SDR"}';
      return WindowsSelection(
        failed?.requested ?? requested,
        item,
        native,
        fallback,
        baseTransfer: baseTransfer,
        diagnostics: [
          if (failed != null) ...[
            ...failed.diagnostics,
            '档位 ${failed.video.id} 输出失败 · $failure',
          ],
          ...diagnostics,
        ],
      );
    }

    final desired = VideoUtils.findTargetVideo(
      candidates,
      requested,
      null,
      null,
      codecs,
    ).$4;
    final prefer = policy == WindowsRange.hdr || policy == WindowsRange.dolby;
    final native = policy != WindowsRange.sdr && hdrActive == true;
    if (ordinary(desired) &&
        !candidates.any((e) => e.id <= requested && !ordinary(e))) {
      return finish(desired, false, null);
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
    if (!wantsHdr) return finish(desired, false, null);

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

    if (native && tryDolby(policy, requested, manual: manual)) {
      final dv = pick(
        (e) =>
            dolby(e) &&
            verified[e] != null &&
            baseLayerTransfer(verified[e]!) != null &&
            !StreamMetadata.fromCodec(e.codecs).isDolbyVisionProfile5,
      );
      if (dv != null) {
        final meta = verified[dv]!;
        final transfer = baseLayerTransfer(meta)!;
        final base = transfer == 'hlg' ? 'HLG' : 'HDR10';
        return finish(
          dv,
          true,
          '杜比视界 ${meta.dolbyVisionProfileLabel} · $base 兼容层，未应用动态元数据',
          baseTransfer: transfer,
        );
      }
    }
    if (native) {
      final hdr = pick((e) => e.id == VideoQuality.hdr.code && !dolby(e));
      if (hdr != null) {
        return finish(
          hdr,
          true,
          dvRejection != null
              ? '$dvRejection，改用独立 HDR 轨道'
              : wantsDolby
              ? '改用独立 HDR 轨道'
              : null,
        );
      }
    }
    final sdr = pick(ordinary);
    if (sdr == null) return null;
    return finish(sdr, false, switch (policy) {
      WindowsRange.sdr => '已强制 SDR',
      _ when hdrActive != true => '当前屏幕未确认已开启 HDR',
      _ => dvRejection ?? '没有可安全播放的 HDR 轨道',
    });
  }
}
