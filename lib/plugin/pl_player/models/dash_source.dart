import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';

/// 音视频必须来自同一次选流响应，不能组合不同批次的签名地址。
typedef DashTrackPair = ({DashTrackSource video, DashTrackSource audio});

/// 当前播放会话是否仍与这份数据源绑定。
typedef DashSessionValidity = bool Function();

/// 原始 DASH 单轨输入的不可变快照。
///
/// 只接受 HTTPS 的 B 站媒体地址。初始化段与索引范围都是 `起始-结束`
/// 形式的绝对闭区间。地址与签名只保存在内存中，不写入日志或错误信息。
final class DashTrackSource {
  DashTrackSource({
    required this.id,
    required this.codecid,
    required this.codec,
    required this.bandwidth,
    required this.initialization,
    required this.indexRange,
    required List<Uri> uris,
    this.frameRate,
    this.width,
    this.height,
  }) : uris = List<Uri>.unmodifiable(uris);

  /// 接口返回的轨道 ID（画质或音质 ID）。
  final int id;
  final int codecid;
  final String codec;
  final int bandwidth;
  final String initialization;
  final String indexRange;

  /// 主地址在前，备用地址在后；全部来自同一轨的授权列表。
  final List<Uri> uris;
  final double? frameRate;
  final int? width;
  final int? height;

  /// DASH frame rates may be rational, for example 60000/1001.
  static double? parseFrameRate(String? raw) {
    if (raw == null) return null;
    final parts = raw.trim().split('/');
    if (parts.length > 2) return null;
    final numerator = double.tryParse(parts.first);
    final denominator = parts.length == 1 ? 1 : double.tryParse(parts.last);
    if (numerator == null || denominator == null || denominator <= 0) return null;
    final result = numerator / denominator;
    return result.isFinite && result > 0 ? result : null;
  }

  static final RegExp _rangePattern = RegExp(r'^([0-9]+)-([0-9]+)$');

  /// 必要字段、区间、尺寸与地址均有效时才可交给系统播放路径。
  bool get isValid {
    if (id <= 0 || codecid < 0 || bandwidth <= 0) return false;
    if (codec.trim().isEmpty) return false;
    if (initialization.trim().isEmpty || indexRange.trim().isEmpty) {
      return false;
    }
    if (!_validRange(initialization) || !_validRange(indexRange)) {
      return false;
    }
    if (uris.isEmpty) return false;
    for (final uri in uris) {
      if (!DashSource.isAuthorizedMediaUri(uri)) return false;
    }
    final rate = frameRate;
    if (rate != null && (!rate.isFinite || rate <= 0)) return false;
    if (width != null || height != null) {
      final w = width;
      final h = height;
      if (w == null || h == null || w <= 0 || h <= 0) return false;
    }
    return true;
  }

  bool sameRepresentation(DashTrackSource other) =>
      id == other.id &&
      codecid == other.codecid &&
      codec.trim() == other.codec.trim() &&
      initialization.trim() == other.initialization.trim() &&
      indexRange.trim() == other.indexRange.trim();

  static bool _validRange(String value) {
    final match = _rangePattern.firstMatch(value.trim());
    if (match == null) return false;
    final start = int.tryParse(match.group(1)!);
    final end = int.tryParse(match.group(2)!);
    return start != null && end != null && start >= 0 && end >= start;
  }
}

/// 一次在线点播选中内容的原始双轨 DASH 输入。
///
/// 只在 iOS 正常在线点播且音视频来源、索引和会话均有效时创建。系统适配层
/// 可直接读取原始地址、初始化段、索引范围和时长；mpv 仍沿用页面传入的
/// videoSource/audioSource 与 EDL。
final class DashSource {
  DashSource({
    required this.video,
    required this.audio,
    required this.playbackId,
    required this.cid,
    required this.duration,
    this.aid,
    this.bvid,
    this.epId,
    this.seasonId,
    this.minBufferTime,
    required this._renewPair,
    this._reserveRenewal,
    this._isSessionValid,
  });

  final DashTrackSource video;
  final DashTrackSource audio;

  /// 创建该输入时的播放身份。与 cid 等共同约束会话，不绑定选轨请求编号。
  final int playbackId;
  final int cid;
  final int? aid;
  final String? bvid;
  final int? epId;
  final int? seasonId;

  /// 内容总时长。
  final Duration duration;
  final double? minBufferTime;

  final Future<DashTrackPair> Function() _renewPair;
  final bool Function({required bool retryOnReopen})? _reserveRenewal;
  final DashSessionValidity? _isSessionValid;
  Future<DashTrackPair>? _renewal;
  DashTrackPair? _renewed;
  bool _reopening = false;
  bool _hasRequestedRenewal = false;

  /// The original tracks identify the selection. Each new lease starts with
  /// the last validated pair, including its current CDN and backup addresses.
  DashTrackPair get activeTracks => _renewed ?? (video: video, audio: audio);
  DashTrackPair? get renewedTracks => _renewed;

  /// A suspended lease may hold a failed future or a now-expired renewal.
  /// Only a new upstream rejection during this one reopen may retry it.
  /// Healthy resumes never call this or cause a play URL request.
  void beginForegroundReopen() {
    _reopening = true;
    _renewal = null;
  }

  void finishForegroundReopen() => _reopening = false;

  Future<List<Uri>> renewTrack(bool forVideo) async {
    if (!isValid) throw StateError('播放会话已变化');
    var request = _renewal;
    if (request == null) {
      final retry = _reopening && _hasRequestedRenewal;
      if (_reserveRenewal?.call(retryOnReopen: retry) == false) {
        throw StateError('当前无法续期播放地址');
      }
      _hasRequestedRenewal = true;
      request = _renewal = Future.sync(_renewPair);
    }
    final DashTrackPair pair;
    try {
      pair = await request;
    } on Object {
      throw StateError('刷新播放地址失败');
    }
    if (!identical(_renewal, request) || !isValid) {
      throw StateError('播放会话已变化');
    }
    if (!video.sameRepresentation(pair.video) ||
        !audio.sameRepresentation(pair.audio) ||
        !pair.video.isValid ||
        !pair.audio.isValid) {
      throw StateError('刷新结果与当前轨道不一致');
    }
    _renewed = pair;
    return (forVideo ? pair.video : pair.audio).uris;
  }

  /// 结构与当前会话均有效时返回 true。
  bool get isValid {
    if (playbackId <= 0 || cid <= 0) return false;
    if (aid != null && aid! <= 0) return false;
    if (duration <= Duration.zero) return false;
    final buffer = minBufferTime;
    if (buffer != null && (!buffer.isFinite || buffer < 0)) return false;
    if (!video.isValid || !audio.isValid) return false;
    final check = _isSessionValid;
    if (check != null) {
      try {
        if (!check()) return false;
      } catch (_) {
        return false;
      }
    }
    return true;
  }

  /// 按实际目标主机生成已有播放所需的最少请求头。
  ///
  /// 只对已授权且属于当前音视频地址同源主机的目标返回播放器现有的
  /// User-Agent 与 Referer，不添加账户 Cookie、Authorization 或 token。
  Map<String, String> headersFor(Uri target) {
    if (!isAuthorizedMediaUri(target)) return const {};
    final origin = _originKey(target);
    bool includes(DashTrackSource track) =>
        track.uris.any((uri) => _originKey(uri) == origin);
    final renewed = _renewed;
    final allowed =
        includes(video) ||
        includes(audio) ||
        (renewed != null &&
            (includes(renewed.video) || includes(renewed.audio)));
    if (!allowed) return const {};
    return const {
      'user-agent': BrowserUa.pc,
      'referer': HttpString.baseUrl,
    };
  }

  static int _effectivePort(Uri uri) {
    if (uri.hasPort) return uri.port;
    if (uri.scheme == 'https') return 443;
    if (uri.scheme == 'http') return 80;
    return 0;
  }

  static String _originKey(Uri uri) =>
      '${uri.host.toLowerCase()}:${_effectivePort(uri)}';

  /// 解析单个媒体地址：允许无端口的 HTTP 升级为 HTTPS，其余只接受已授权
  /// 的 HTTPS B 站媒体主机，不接受凭据、片段或非法端口。
  static Uri? tryMediaUri(String raw) {
    final parsed = Uri.tryParse(raw.trim());
    if (parsed == null) return null;
    final Uri candidate;
    if (parsed.scheme == 'https') {
      candidate = parsed;
    } else if (parsed.scheme == 'http' && !parsed.hasPort) {
      candidate = parsed.replace(scheme: 'https');
    } else {
      return null;
    }
    return isAuthorizedMediaUri(candidate) ? candidate : null;
  }

  /// 是否属于已授权的 B 站媒体主机。
  static bool isAuthorizedMediaHost(String host) {
    final value = host.toLowerCase();
    if (value.isEmpty) return false;
    if (value == 'bilivideo.com' ||
        value == 'bilivideo.cn' ||
        value == 'bilibili.com' ||
        value == 'upos-hz-mirrorakam.akamaized.net') {
      return true;
    }
    if (value.endsWith('.bilivideo.com') ||
        value.endsWith('.bilivideo.cn') ||
        value.endsWith('.bilibili.com')) {
      return true;
    }
    return (value.startsWith('upos-') || value.startsWith('proxy-')) &&
        value.endsWith('.akamaized.net');
  }

  /// 是否为可交给传输层的已授权 HTTPS 媒体地址。
  static bool isAuthorizedMediaUri(Uri uri) {
    if (uri.scheme != 'https') return false;
    if (uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasFragment) {
      return false;
    }
    final port = uri.hasPort ? uri.port : 443;
    if (port <= 0 || port > 65535) return false;
    return isAuthorizedMediaHost(uri.host);
  }
}
