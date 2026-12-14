import 'package:PiliPlus/models/common/video/video_decode_type.dart';

/// Transfer characteristics as defined by ISO/IEC 23001-8 (the `colr` box).
enum HdrTransferFunction {
  /// The transfer function was not provided.
  unknown,

  /// Traditional SDR transfer functions, e.g. BT.709 or sRGB.
  sdr,

  /// SMPTE ST 2084 (PQ), used by HDR10.
  pq,

  /// ARIB STD-B67 (HLG).
  hlg,

  /// A transfer function that is known but is not SDR, PQ or HLG.
  other;

  static HdrTransferFunction fromCode(int? transfer) => switch (transfer) {
    16 => pq,
    18 => hlg,
    1 || 6 || 7 => sdr,
    null => unknown,
    _ => other,
  };
}

/// The compatibility identifier declared by a Dolby Vision stream.
enum DolbyVisionCompatibility {
  /// No identifier was provided, or it is not one of the defined values.
  unknown,

  /// The stream is not backwards compatible with a non-DV base layer.
  none,

  /// HDR10 compatible base layer (Dolby Vision profile 8.1).
  hdr10,

  /// SDR compatible base layer.
  sdr,

  /// HLG compatible base layer (Dolby Vision profile 8.4).
  hlg;

  static DolbyVisionCompatibility fromId(int? compatibilityId) =>
      switch (compatibilityId) {
        0 => none,
        1 => hdr10,
        2 => sdr,
        4 => hlg,
        _ => unknown,
      };
}

/// A base layer that can be displayed when native Dolby Vision is unavailable.
enum DolbyVisionBaseLayer {
  /// There is no usable base layer, either because the stream is not Dolby
  /// Vision, it is profile 5, or it explicitly declares no compatibility.
  none,

  /// The base layer cannot be verified from the available information.
  unknown,

  /// An SDR compatible base layer.
  sdr,

  /// A PQ/HDR10 compatible base layer.
  hdr10,

  /// An HLG compatible base layer.
  hlg,
}

/// Immutable metadata parsed from a codec string and optional colour/DV
/// information.
///
/// This class is pure Dart so it can be used while parsing API responses,
/// before a player or a platform view exists.
class StreamMetadata {
  const StreamMetadata({
    this.codec,
    this.format,
    this.dvProfile,
    this.dvLevel,
    this.compatibilityId,
    this.transfer,
    this.rpuPresentFlag,
    this.elPresentFlag,
    this.blPresentFlag,
    this.baseLayer = DolbyVisionBaseLayer.none,
  });

  /// Parses [codec] and the optional Dolby Vision compatibility identifier and
  /// MP4 transfer characteristics.
  ///
  /// [codec] is matched case-insensitively and supports `dvh1`/`dvhe`.
  /// The Dolby Vision profile and level are taken from the second and third
  /// components of a codec such as `dvh1.08.07` (profile 8, level 7).
  ///
  /// The codec string alone cannot distinguish profile 8.1 from 8.4: a
  /// profile 8 stream only gets a verified HDR10 or HLG base layer when
  /// [transfer] is 16 (PQ) or 18 (HLG), and a known [compatibilityId]
  /// agrees with it. Profile 5 is never treated as a compatible base layer.
  factory StreamMetadata.fromCodec(
    String? codec, {
    int? compatibilityId,
    int? transfer,
    bool? rpuPresentFlag,
    bool? elPresentFlag,
    bool? blPresentFlag,
  }) {
    final normalized = codec?.trim();
    final format = VideoDecodeFormatType.tryParse(normalized);
    final isDolbyVision = format == VideoDecodeFormatType.DVH1;
    final (profile, level) = isDolbyVision && normalized != null
        ? _parseDolbyVisionProfileLevel(normalized)
        : (null, null);

    return StreamMetadata(
      codec: normalized == null || normalized.isEmpty ? null : normalized,
      format: format,
      dvProfile: profile,
      dvLevel: level,
      compatibilityId: compatibilityId,
      transfer: transfer,
      rpuPresentFlag: rpuPresentFlag,
      elPresentFlag: elPresentFlag,
      blPresentFlag: blPresentFlag,
      baseLayer: _resolveBaseLayer(
        isDolbyVision: isDolbyVision,
        profile: profile,
        compatibilityId: compatibilityId,
        transfer: transfer,
      ),
    );
  }

  /// The original codec string, trimmed. Null when missing or empty.
  final String? codec;

  /// The container-level decode format, or null when it is unknown.
  final VideoDecodeFormatType? format;

  /// Dolby Vision profile, e.g. 8 for `dvh1.08.07`.
  final int? dvProfile;

  /// Dolby Vision level, e.g. 7 for `dvh1.08.07`.
  final int? dvLevel;

  /// Dolby Vision `bl_signal_compatibility_id`, when supplied.
  final int? compatibilityId;

  /// MP4 transfer characteristics (`colr`/`transfer_characteristics`).
  final int? transfer;

  /// Dolby Vision `rpu_present_flag`, when read from a `dvcC`/`dvvC` box.
  final bool? rpuPresentFlag;

  /// Dolby Vision `el_present_flag`, when read from a `dvcC`/`dvvC` box.
  final bool? elPresentFlag;

  /// Dolby Vision `bl_present_flag`, when read from a `dvcC`/`dvvC` box.
  final bool? blPresentFlag;

  /// The verified or declared base layer of this stream.
  final DolbyVisionBaseLayer baseLayer;

  /// Whether the codec string denotes Dolby Vision.
  bool get isDolbyVision => format == VideoDecodeFormatType.DVH1;

  /// Whether this is Dolby Vision profile 5, which has no HDR10/HLG base layer.
  bool get isDolbyVisionProfile5 => isDolbyVision && dvProfile == 5;

  /// Whether a complete Dolby Vision configuration record supplied [dvProfile],
  /// [compatibilityId] and the RPU/EL/BL flags.
  ///
  /// A codec string alone never satisfies this; the flags are only populated
  /// from an explicit `dvcC`/`dvvC` box.
  bool get hasDvConfigEvidence =>
      isDolbyVision &&
      dvProfile != null &&
      compatibilityId != null &&
      rpuPresentFlag != null &&
      elPresentFlag != null &&
      blPresentFlag != null;

  /// Alias for [dvProfile].
  int? get profile => dvProfile;

  /// Alias for [dvLevel].
  int? get level => dvLevel;

  /// The transfer function inferred from [transfer].
  HdrTransferFunction get transferFunction =>
      HdrTransferFunction.fromCode(transfer);

  /// Whether the source uses the PQ transfer function.
  bool get isPq => transfer == 16;

  /// Whether the source uses the HLG transfer function.
  bool get isHlg => transfer == 18;

  /// The compatibility declared by [compatibilityId].
  DolbyVisionCompatibility get compatibility =>
      DolbyVisionCompatibility.fromId(compatibilityId);

  /// Whether the base layer is verified as HDR10 or HLG.
  bool get hasVerifiedBaseLayer =>
      baseLayer == DolbyVisionBaseLayer.hdr10 ||
      baseLayer == DolbyVisionBaseLayer.hlg;

  /// Alias for [hasVerifiedBaseLayer].
  bool get isCompatibleBaseLayer => hasVerifiedBaseLayer;

  /// Whether a PQ/HDR10 compatible base layer was verified.
  bool get isHdr10Compatible => baseLayer == DolbyVisionBaseLayer.hdr10;

  /// Whether an HLG compatible base layer was verified.
  bool get isHlgCompatible => baseLayer == DolbyVisionBaseLayer.hlg;

  /// A human-readable Dolby Vision profile, e.g. `5`, `8`, `8.1` or `8.4`.
  ///
  /// Profile 8 only gets a sub-profile when the compatibility identifier
  /// unambiguously identifies it. Null for non-DV and unknown profile values.
  String? get dolbyVisionProfileLabel {
    if (!isDolbyVision) return null;
    final profile = dvProfile;
    if (profile == null) return null;
    if (profile != 8) return '$profile';
    return switch (compatibilityId) {
      1 => '8.1',
      2 => '8.2',
      4 => '8.4',
      _ => '8',
    };
  }

  static (int?, int?) _parseDolbyVisionProfileLevel(String codec) {
    final parts = codec.split('.');
    int? parse(int index) {
      if (index >= parts.length) return null;
      final value = int.tryParse(parts[index]);
      return value != null && value >= 0 ? value : null;
    }

    return (parse(1), parse(2));
  }

  static DolbyVisionBaseLayer _resolveBaseLayer({
    required bool isDolbyVision,
    required int? profile,
    required int? compatibilityId,
    required int? transfer,
  }) {
    if (!isDolbyVision) return DolbyVisionBaseLayer.none;

    // Profile 5 uses a proprietary IPT colour representation. It must never be
    // presented as an HDR10 or HLG compatible base layer, even when the
    // container happens to carry a PQ/HLG transfer or a compatibility id.
    if (profile == 5) return DolbyVisionBaseLayer.none;

    // Only profile 8 has a defined, single-layer compatible base layer. Other
    // profiles need per-stream verification and are not upgraded here.
    if (profile != 8) return DolbyVisionBaseLayer.unknown;

    return switch ((compatibilityId, transfer)) {
      (0, _) => DolbyVisionBaseLayer.none,
      (1, 16) => DolbyVisionBaseLayer.hdr10,
      (4, 18) => DolbyVisionBaseLayer.hlg,
      (2, 1 || 6 || 7) => DolbyVisionBaseLayer.sdr,
      _ => DolbyVisionBaseLayer.unknown,
    };
  }

  @override
  String toString() =>
      'StreamMetadata(codec: $codec, dvProfile: $dvProfile, '
      'dvLevel: $dvLevel, compatibilityId: $compatibilityId, '
      'transfer: $transfer, rpu: $rpuPresentFlag, el: $elPresentFlag, '
      'bl: $blPresentFlag, baseLayer: ${baseLayer.name})';
}
