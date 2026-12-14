import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/hevc_color.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';

/// Inspect one DASH video sample entry. Never infer a base layer from the
/// quality menu or combine color and DV boxes from different tracks.
StreamMetadata? readDvEntry(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  StreamMetadata? visit(int start, int end, int depth) {
    const path = ['moov', 'trak', 'mdia', 'minf', 'stbl', 'stsd'];
    int? profile, level, compatibility;
    ({int primaries, int transfer, int matrix})? colr, vui;
    var sawConfig = false;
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
          if (size < 18 || colr != null) return null;
          final mode = String.fromCharCodes(bytes, body, body + 4);
          if (mode != 'nclx' && mode != 'nclc') return null;
          colr = (
            primaries: data.getUint16(body + 4),
            transfer: data.getUint16(body + 6),
            matrix: data.getUint16(body + 8),
          );
        } else if (type == 'hvcC') {
          if (sawConfig) return null;
          sawConfig = true;
          vui = readHevcColor(Uint8List.sublistView(bytes, body, start + size));
        }
      }
      start += size;
    }
    if (profile == null) return null;
    int? transfer;
    for (final signal in [?colr, ?vui]) {
      // H.273 code 2 is unspecified. Never override a conflicting declaration.
      if (signal.primaries != 9 && signal.primaries != 2 ||
          signal.matrix != 9 && signal.matrix != 2) {
        return null;
      }
      if (signal.transfer == 2) continue;
      if (transfer != null && transfer != signal.transfer) return null;
      transfer = signal.transfer;
    }
    return StreamMetadata.fromCodec(
      'dvhe.$profile.$level',
      compatibilityId: compatibility,
      transfer: transfer,
    );
  }

  return visit(0, bytes.length, 0);
}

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

class DvProbe {
  const DvProbe(
    this.status, {
    this.metadata,
    this.attempts = 0,
    this.playbackUri,
  });
  // Use the same representation that supplied the initialization bytes.
  // Never include this signed URI in diagnostics.
  final Uri? playbackUri;
  final String status;
  final StreamMetadata? metadata;
  final int attempts;

  String get report {
    final m = metadata;
    return [
      'DV $status',
      if (m?.dvProfile != null) 'Profile ${m!.dolbyVisionProfileLabel}',
      if (m?.dvLevel != null) 'Level ${m!.dvLevel}',
      if (m?.compatibilityId != null) '兼容 ID ${m!.compatibilityId}',
      if (m?.transfer != null) 'transfer ${m!.transfer}',
      if (attempts > 0) '请求 $attempts 次',
    ].join(' · ');
  }
}

const _limit = 256 * 1024;

Future<StreamMetadata?> readLocalDv(File file) async {
  try {
    final input = await file.open();
    try {
      return readDvEntry(await input.read(_limit));
    } finally {
      await input.close();
    }
  } on FileSystemException {
    return null;
  }
}

int dvPrefixLength(VideoItem track) {
  final range = RegExp(r'^0-(\d+)$')
      .firstMatch(track.initialization?.trim() ?? '');
  final end = int.tryParse(range?.group(1) ?? '');
  if (end != null && end >= 7 && end < _limit) return end + 1;
  final index = int.tryParse(track.indexRange?.split('-').first ?? '');
  return index != null && index >= 8 && index <= _limit ? index : _limit;
}

bool allowDvRedirect(Uri from, Uri to) =>
    to.scheme == 'https' &&
    to.userInfo.isEmpty &&
    to.port == from.port &&
    (to.host == from.host ||
        const [
          '.bilivideo.com',
          '.bilivideo.cn',
          '.bilibili.com',
        ].any(to.host.endsWith));

Future<Uint8List> readDvPrefix(Stream<List<int>> stream, int length) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    final remaining = length - bytes.length;
    if (chunk.length >= remaining) {
      bytes.add(
        chunk.length == remaining ? chunk : chunk.sublist(0, remaining),
      );
      break;
    }
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

Future<Uint8List> _fetch(Uri uri, int length) async {
  final client = HttpClient()..userAgent = BrowserUa.pc;
  Future<Uint8List> requestPrefix() async {
    for (var hop = 0; hop <= 2; hop++) {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-${length - 1}');
      request.headers.set(
        HttpHeaders.refererHeader,
        'https://www.bilibili.com/',
      );
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final response = await request.close();
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (response.isRedirect && location != null) {
        final next = uri.resolve(location);
        if (!allowDvRedirect(uri, next)) break;
        await response.listen(null).cancel();
        uri = next;
        continue;
      }
      if (response.statusCode == HttpStatus.partialContent) {
        final range = response.headers.value(HttpHeaders.contentRangeHeader);
        if (range == null ||
            !RegExp(r'^bytes 0-\d+/', caseSensitive: false).hasMatch(range)) {
          throw const FormatException('范围不匹配');
        }
      } else if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      return readDvPrefix(response, length);
    }
    throw const FormatException('重定向受限');
  }

  try {
    return await requestPrefix().timeout(const Duration(seconds: 2));
  } finally {
    client.close(force: true);
  }
}

Future<DvProbe> probeDv(
  VideoItem track, {
  String? preferredUrl,
  Future<Uint8List> Function(Uri, int) fetch = _fetch,
}) async {
  final advertised = StreamMetadata.fromCodec(track.codecs);
  if (advertised.dvProfile != null && advertised.dvProfile != 8) {
    return DvProbe(
      advertised.isDolbyVisionProfile5 ? '无兼容层，需动态映射' : '不支持该配置',
      metadata: advertised,
    );
  }
  final urls = <Uri>{};
  for (final raw in [?preferredUrl, ...track.playUrls]) {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) continue;
    if (uri.scheme == 'https') urls.add(uri);
    if (uri.scheme == 'http' && !uri.hasPort) {
      urls.add(uri.replace(scheme: 'https'));
    }
  }
  var status = '缺少可用 HTTPS 地址';
  var attempts = 0;
  for (final uri in urls.take(2)) {
    attempts++;
    try {
      final bytes = await fetch(uri, dvPrefixLength(track));
      final meta = readDvEntry(bytes);
      if (meta == null) {
        status = '初始化段缺失、损坏或色彩冲突';
        continue;
      }
      final result = meta.isDolbyVisionProfile5
          ? '无兼容层，需动态映射'
          : meta.hasVerifiedBaseLayer
          ? '初始化段已确认兼容层'
          : baseLayerTransfer(meta) != null
          ? '初始化段缺少传递函数，需验帧'
          : '兼容标识与色彩信令不匹配';
      return DvProbe(
        result,
        metadata: meta,
        attempts: attempts,
        playbackUri: uri,
      );
    } on TimeoutException {
      status = '初始化段超时';
    } on HttpException catch (error) {
      status = RegExp(r'^HTTP \d{3}$').hasMatch(error.message)
          ? error.message
          : '网络错误';
    } on FormatException {
      status = '读取范围或重定向不合规';
    } catch (_) {
      status = '初始化段请求失败';
    }
  }
  return DvProbe(status, metadata: advertised, attempts: attempts);
}
