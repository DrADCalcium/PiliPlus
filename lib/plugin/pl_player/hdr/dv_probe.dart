import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';

/// Inspect one DASH video sample entry. Never infer a base layer from the
/// quality menu or combine color and DV boxes from different tracks.
StreamMetadata? readDvEntry(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  StreamMetadata? visit(int start, int end, int depth) {
    const path = ['moov', 'trak', 'mdia', 'minf', 'stbl', 'stsd'];
    int? profile, level, compatibility, transfer;
    while (start < end) {
      if (end - start < 8) return null;
      final size = data.getUint32(start);
      if (size < 8 || size > end - start) return null;
      final type = String.fromCharCodes(bytes, start + 4, start + 8);
      final body = start + 8;
      if (depth < path.length && type == path[depth]) {
        final offset = type == 'stsd' ? 8 : 0;
        final result = visit(body + offset, start + size, depth + 1);
        if (result != null) return result;
      } else if (depth == path.length &&
          const {'dvh1', 'dvhe', 'hvc1', 'hev1'}.contains(type)) {
        return visit(body + 78, start + size, depth + 1);
      } else if (depth == path.length + 1) {
        if (type == 'dvcC' || type == 'dvvC') {
          if (size < 13 || profile != null || data.getUint8(body) != 1) {
            return null;
          }
          final flags = data.getUint16(body + 2);
          if ((flags & 3) != 1) {
            return null; // BL present, no enhancement layer.
          }
          profile = flags >> 9;
          level = (flags >> 3) & 63;
          compatibility = data.getUint8(body + 4) >> 4;
        } else if (type == 'colr') {
          if (size < 18 || transfer != null) return null;
          final mode = String.fromCharCodes(bytes, body, body + 4);
          if (mode != 'nclx' && mode != 'nclc') return null;
          if (data.getUint16(body + 4) != 9 || data.getUint16(body + 8) != 9) {
            return null;
          }
          transfer = data.getUint16(body + 6);
        }
      }
      start += size;
    }
    return profile == null
        ? null
        : StreamMetadata.fromCodec(
            'dvhe.$profile.$level',
            compatibilityId: compatibility,
            transfer: transfer,
          );
  }

  return visit(0, bytes.length, 0);
}

Future<StreamMetadata?> probeDv(VideoItem track) async {
  final advertised = StreamMetadata.fromCodec(track.codecs);
  if (advertised.dvProfile != null && advertised.dvProfile != 8) return null;
  final range = RegExp(r'^0-(\d+)$').firstMatch(track.initialization ?? '');
  final end = int.tryParse(range?.group(1) ?? '');
  final uri = Uri.tryParse(track.playUrls.firstOrNull ?? '');
  if (uri == null ||
      uri.scheme != 'https' ||
      end == null ||
      end < 8 ||
      end >= 262144) {
    return null;
  }
  final client = HttpClient()..userAgent = BrowserUa.pc;
  Future<StreamMetadata?> fetch() async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-$end');
    request.headers.set(HttpHeaders.refererHeader, 'https://www.bilibili.com/');
    final response = await request.close();
    if (response.statusCode != HttpStatus.partialContent ||
        response.headers
                .value(HttpHeaders.contentRangeHeader)
                ?.startsWith('bytes 0-$end/') !=
            true) {
      return null;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > end + 1) return null;
      bytes.add(chunk);
    }
    if (bytes.length != end + 1) return null;
    return readDvEntry(bytes.takeBytes());
  }

  try {
    return await fetch().timeout(const Duration(seconds: 2));
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}
