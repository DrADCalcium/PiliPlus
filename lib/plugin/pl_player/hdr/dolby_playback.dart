import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';

/// Whether [meta] carries the explicit Dolby Vision configuration needed to
/// drive RPU dynamic mapping for profile 5.
///
/// This is intentionally strict. A profile 5 codec string alone, or any
/// metadata without a decoded `dvcC`/`dvvC` record, is never a candidate.
/// `rpuPresentFlag` is only configuration evidence from the initialization
/// segment; it does not prove that a frame contains or applied an RPU. Output
/// evaluation must separately confirm the actual reshaping pass and layer.
/// Profile 5 is also never a compatible HDR10/HLG base layer; callers must map
/// its IPT signal instead of presenting it as a base layer.
bool isProfile5MappingCandidate(StreamMetadata meta) =>
    meta.isDolbyVision &&
    meta.hasDvConfigEvidence &&
    meta.dvProfile == 5 &&
    meta.compatibilityId == 0 &&
    meta.rpuPresentFlag == true &&
    meta.blPresentFlag == true &&
    meta.elPresentFlag == false;

/// A missing colour description can only be resolved behind the hidden
/// surface. No pixels are revealed before checking the post-filter signal.
String? baseLayerTransfer(StreamMetadata meta) {
  if (meta.hasVerifiedBaseLayer) return meta.isHlgCompatible ? 'hlg' : 'pq';
  if (meta.dvProfile != 8 || meta.transfer != null) return null;
  return switch (meta.compatibilityId) {
    1 => 'pq',
    4 => 'hlg',
    _ => null,
  };
}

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
  bool get isDynamic => !useBaseLayer;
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
