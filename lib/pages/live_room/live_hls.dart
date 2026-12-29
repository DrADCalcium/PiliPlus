import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/codec.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/format.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/stream.dart';
import 'package:PiliPlus/models_new/live/live_room_play_info/url_info.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';

/// Use the same URL validation as the actual AVPlayer open, including HTTPS,
/// the playlist extension, and malformed or ambiguous host rejection.
bool _isPlaylist(String value) {
  try {
    DirectSystemInput(source: value, local: false, live: true);
    return true;
  } on ArgumentError {
    return false;
  }
}

/// Only expose routes that can be selected in the Flutter live menu.
/// A saved CDN/codec preference must not override an available requested QN.
List<Stream> liveHlsStreams(
  List<Stream> streams, {
  required LiveQuality requested,
  String? cdn,
}) {
  final result = <Stream>[];
  var hasRequested = false;
  for (final stream in streams) {
    if (stream.protocolName != 'http_hls') continue;
    final formats = <Format>[];
    for (final format in stream.format) {
      if (format.formatName != 'ts' && format.formatName != 'fmp4') continue;
      final codecs = <CodecItem>[];
      for (final codec in format.codec) {
        if (codec.codecName != 'avc' && codec.codecName != 'hevc') continue;
        if (!codec.baseUrl.startsWith('/')) continue;
        final routes = codec.urlInfo.where((url) {
          return _isPlaylist(liveHlsUrl(codec, url));
        }).toList();
        if (routes.isEmpty) continue;
        // A custom host cannot safely replace the host of a signed playlist.
        // Prefer it only if the server supplied its matching signature.
        if (cdn != null) {
          final index = routes.indexWhere((url) => url.host == cdn);
          if (index > 0) routes.insert(0, routes.removeAt(index));
        }
        hasRequested |= codec.currentQn == requested;
        codecs.add(
          CodecItem(
            codecName: codec.codecName,
            currentQn: codec.currentQn,
            acceptQn: codec.acceptQn,
            baseUrl: codec.baseUrl,
            urlInfo: routes,
          ),
        );
      }
      if (codecs.isNotEmpty) {
        formats.add(Format(formatName: format.formatName, codec: codecs));
      }
    }
    if (formats.isNotEmpty) {
      result.add(Stream(protocolName: stream.protocolName, format: formats));
    }
  }
  if (hasRequested) {
    for (final stream in result) {
      for (final format in stream.format) {
        format.codec.removeWhere((codec) => codec.currentQn != requested);
      }
      stream.format.removeWhere((format) => format.codec.isEmpty);
    }
    result.removeWhere((stream) => stream.format.isEmpty);
  }
  return result;
}

/// The API can include the '?' in base_url and return the query without a
/// leading delimiter in url_info. Do not parse and re-encode signed URLs.
String liveHlsUrl(CodecItem codec, UrlInfo route) =>
    route.host + codec.baseUrl + route.extra;
