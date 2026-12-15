import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/models/video/play/url.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/dolby_playback.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/hevc_color.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/stream_metadata.dart';

export 'dolby_playback.dart' show baseLayerTransfer, isProfile5MappingCandidate;

/// Inspect one DASH video sample entry. Never infer a base layer from the
/// quality menu or combine color and DV boxes from different tracks.
StreamMetadata? readDvEntry(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  StreamMetadata? visit(int start, int end, int depth) {
    const path = ['moov', 'trak', 'mdia', 'minf', 'stbl', 'stsd'];
    int? profile, level, compatibility;
    bool? rpuPresent, elPresent, blPresent;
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
          profile = flags >> 9;
          level = (flags >> 3) & 63;
          rpuPresent = ((flags >> 2) & 1) == 1;
          elPresent = ((flags >> 1) & 1) == 1;
          blPresent = (flags & 1) == 1;
          // Profiles with a compatible base layer keep the historical
          // single-layer requirement. Profile 5 is handled separately: its
          // flags are evidence for RPU dynamic mapping, never a base layer.
          if (profile != 5 && (!blPresent || elPresent)) {
            return null;
          }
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
    final codec = 'dvhe.$profile.$level';
    if (profile == 5) {
      // Profile 5 uses a proprietary IPT/PQ signal. Its `colr` and SPS are not
      // a BT.2020 YUV compatible base layer and must not be validated as one;
      // only the explicit configuration record is evidence for mapping.
      return StreamMetadata.fromCodec(
        codec,
        compatibilityId: compatibility,
        rpuPresentFlag: rpuPresent,
        elPresentFlag: elPresent,
        blPresentFlag: blPresent,
      );
    }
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
      codec,
      compatibilityId: compatibility,
      transfer: transfer,
      rpuPresentFlag: rpuPresent,
      elPresentFlag: elPresent,
      blPresentFlag: blPresent,
    );
  }

  return visit(0, bytes.length, 0);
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
      if (m?.hasDvConfigEvidence == true)
        '配置 RPU/BL/EL ${m!.rpuPresentFlag! ? 1 : 0}/${m.blPresentFlag! ? 1 : 0}/${m.elPresentFlag! ? 1 : 0}',
      if (attempts > 0) '请求 $attempts 次',
    ].join(' · ');
  }
}

const _limit = 256 * 1024;

// 本地文件只按顶层 box 跳转查找 moov，限制扫描次数和单次读取的字节数，
// 避免大 mdat 被读入内存或异常文件造成过量分配。
const _maxLocalBoxes = 512;
const _maxLocalMoovBytes = 16 * 1024 * 1024;

Future<StreamMetadata?> readLocalDv(File file) async {
  try {
    final input = await file.open();
    try {
      final length = await input.length();
      var offset = 0;
      for (var boxes = 0; boxes < _maxLocalBoxes && offset < length; boxes++) {
        final remaining = length - offset;
        if (remaining < 8) return null;
        await input.setPosition(offset);
        final header = await input.read(8);
        if (header.length != 8) return null;
        final view = ByteData.sublistView(header);
        final type = String.fromCharCodes(header, 4, 8);
        final shortSize = view.getUint32(0);
        int size;
        var headerSize = 8;
        if (shortSize == 0) {
          size = remaining;
        } else if (shortSize == 1) {
          if (remaining < 16) return null;
          final tail = await input.read(8);
          if (tail.length != 8) return null;
          final ext = ByteData.sublistView(tail);
          final high = ext.getUint32(0);
          final low = ext.getUint32(4);
          if (high > 0x7fffffff) return null;
          size = high * 0x100000000 + low;
          if (size < 16) return null;
          headerSize = 16;
        } else if (shortSize < 8) {
          return null;
        } else {
          size = shortSize;
        }
        if (size > remaining) return null;
        if (type != 'moov') {
          offset += size;
          continue;
        }
        final payloadSize = size - headerSize;
        if (payloadSize > _maxLocalMoovBytes) return null;
        // 统一写成 8 字节普通 box 头，交给 readDvEntry 解析；不拼接其他轨内容。
        final bytes = Uint8List(8 + payloadSize);
        ByteData.sublistView(bytes).setUint32(0, bytes.length);
        bytes.setRange(4, 8, const [0x6d, 0x6f, 0x6f, 0x76]);
        if (payloadSize > 0) {
          await input.setPosition(offset + headerSize);
          final body = await input.read(payloadSize);
          if (body.length != payloadSize) return null;
          bytes.setRange(8, bytes.length, body);
        }
        return readDvEntry(bytes);
      }
      return null;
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
  bool Function()? isCancelled,
}) async {
  final advertised = StreamMetadata.fromCodec(track.codecs);
  final declaredProfile = advertised.dvProfile;
  // Profile 5 and 8 are the only profiles that can be classified from the
  // initialization segment: 8 has a compatible base layer, 5 may be a mapping
  // candidate. Everything else has no supported path.
  if (declaredProfile != null && declaredProfile != 5 && declaredProfile != 8) {
    return DvProbe('不支持该配置', metadata: advertised);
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
  bool cancelled() => isCancelled?.call() == true;
  for (final uri in urls.take(2)) {
    if (cancelled()) {
      return DvProbe('已取消', metadata: advertised, attempts: attempts);
    }
    attempts++;
    try {
      // Bound every fetch, including injected fetchers, so a selection can
      // never hang forever waiting for an initialization segment.
      final bytes = await fetch(
        uri,
        dvPrefixLength(track),
      ).timeout(const Duration(seconds: 2));
      if (cancelled()) {
        return DvProbe('已取消', metadata: advertised, attempts: attempts);
      }
      final meta = readDvEntry(bytes);
      if (meta == null) {
        status = declaredProfile == 5
            ? '初始化段缺失、损坏或配置不完整'
            : '初始化段缺失、损坏或色彩冲突';
        continue;
      }
      // A declared profile must agree with the explicit container profile.
      // Reject instead of exposing the conflicting configuration as evidence.
      if (declaredProfile != null && meta.dvProfile != declaredProfile) {
        return DvProbe(
          '声明与配置 Profile 冲突',
          metadata: advertised,
          attempts: attempts,
        );
      }
      final String result;
      if (meta.isDolbyVisionProfile5) {
        result = isProfile5MappingCandidate(meta)
            ? 'RPU 动态映射配置已确认'
            : 'Profile 5 配置不完整，禁止动态映射';
      } else if (meta.dvProfile != 8) {
        result = '不支持该配置';
      } else if (meta.hasVerifiedBaseLayer) {
        result = '初始化段已确认兼容层';
      } else if (baseLayerTransfer(meta) != null) {
        result = '初始化段缺少传递函数，需验帧';
      } else {
        result = '兼容标识与色彩信令不匹配';
      }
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
  // Network or parse failures keep the declaration-only metadata: no
  // configuration flags, so it can never become a profile 5 mapping candidate.
  return DvProbe(status, metadata: advertised, attempts: attempts);
}
