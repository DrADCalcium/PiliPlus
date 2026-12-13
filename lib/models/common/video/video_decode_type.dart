// ignore_for_file: constant_identifier_names

enum VideoDecodeFormatType {
  DVH1(['dvh1', 'dvhe']),
  AV1(['av01']),
  HEVC(['hev1', 'hvc1']),
  AVC(['avc1']),
  ;

  String get description => name;
  final List<String> codes;

  const VideoDecodeFormatType(this.codes);

  static VideoDecodeFormatType fromString(String val) {
    final format = tryParse(val);
    if (format == null) {
      throw StateError('Unknown video codec: $val');
    }
    return format;
  }

  /// Safely parses a codec string.
  ///
  /// Matching is case-insensitive and ignores surrounding whitespace. Both
  /// `dvh1` and `dvhe` are recognised as [DVH1]. Missing, empty or unknown
  /// values return null instead of throwing.
  static VideoDecodeFormatType? tryParse(String? val) {
    if (val == null) return null;
    final codec = val.trim().toLowerCase();
    if (codec.isEmpty) return null;
    for (final format in values) {
      for (final code in format.codes) {
        if (codec == code || codec.startsWith('$code.')) return format;
      }
    }
    return null;
  }
}
