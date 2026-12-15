/// 播放诊断与报告文本的统一脱敏入口。
///
/// 报告本身只从白名单字段拼装；本类再做一次兜底清理，避免旧诊断字符串、
/// 异常信息或调用方传入的文本意外带出完整地址、查询参数、签名、凭据、
/// Cookie、用户标识或本机私有路径。
abstract final class DiagnosticsSanitizer {
  static const String redacted = '[已移除]';

  static const String localPathRedacted = '[本地路径已移除]';
  static const String linkRedacted = '[链接已移除]';
  static const String tokenRedacted = '[令牌已移除]';

  static const Set<String> _sensitiveKeys = {
    'token',
    'accesstoken',
    'refreshtoken',
    'idtoken',
    'authtoken',
    'sign',
    'signature',
    'sig',
    'xsignature',
    'key',
    'apikey',
    'accesskey',
    'secret',
    'clientsecret',
    'secretkey',
    'password',
    'passwd',
    'pwd',
    'cookie',
    'setcookie',
    'authorization',
    'proxyauthorization',
    'auth',
    'session',
    'sessionid',
    'sid',
    'sessdata',
    'bilijct',
    'biliticket',
    'dedeuserid',
    'dedeuseridckmd5',
    'upsig',
    'uparams',
    'wrid',
    'qn',
    'platform',
    'gen',
    'trid',
    'uipk',
    'blsid',
    'bnut',
    'csrf',
    'csrftoken',
    'xcsrf',
    'xcsrftoken',
    'buvid',
    'buvid3',
    'buvid4',
    'mid',
    'uid',
    'userid',
    'uname',
    'username',
    'account',
    'email',
    'phone',
    'mobile',
    'tel',
    'deviceid',
    'androidid',
    'idfa',
    'idfv',
    'imei',
    'oaid',
    'mac',
    'ssid',
    'bssid',
    'uuid',
    'deadline',
    'expires',
    'expire',
    'url',
    'uri',
    'path',
    'file',
    'dir',
    'filename',
    'redirect',
    'referer',
    'origin',
    'query',
    'qs',
    'fragment',
    'host',
    'hostname',
    'ip',
    'ipv4',
    'ipv6',
    'remoteaddr',
    'remotehost',
    'localaddr',
  };

  static const List<String> _sensitiveKeyFragments = [
    'token',
    'secret',
    'password',
    'passwd',
    'passcode',
    'cookie',
    'authorization',
    'signature',
    'sessdata',
    'buvid',
    'dedeuserid',
    'csrf',
    'upsig',
    'uparams',
    'biliticket',
    'accesskey',
    'apikey',
    'privatekey',
    'credential',
  ];

  static const List<String> _sensitiveKeySuffixes = [
    'mid',
    'uid',
    'userid',
    'uname',
    'username',
    'email',
    'phone',
    'mobile',
    'deviceid',
    'uuid',
    'mac',
    'ssid',
    'bssid',
    'host',
    'hostname',
    'filepath',
    'filename',
    'path',
    'auth',
    'redirect',
    'referer',
    'origin',
    'query',
    'fragment',
    'url',
    'uri',
  ];

  static final RegExp _sensitiveHeader = RegExp(
    r'''\b(set-cookie|cookie|authorization|proxy-authorization|x-csrf-token|x-bili-[a-z0-9-]+)\s*[:=][^\r\n]*''',
    caseSensitive: false,
  );

  static final RegExp _url = RegExp(
    r'''(?:https?|ftp|ftps|file|rtsp|rtmp|ws|wss|content|data|magnet|ed2k):[^\s"'<>，。；）】]+''',
    caseSensitive: false,
  );

  static final RegExp _protocolRelative = RegExp(
    r'''(^|[\s"'=(\[{:：，。；])(//[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+(?::\d{1,5})?(?:/[^\s"'<>，。；）】]*)?)''',
    caseSensitive: false,
  );

  static final RegExp _bareHost = RegExp(
    r'''\b(?:[A-Za-z0-9-]+\.)+(?:com|cn|net|org|io|tv|xyz|top|info|me|co|gov|edu|local|lan|internal)(?::\d{1,5})?(?:/[^\s"'<>，。；）】]*)?''',
    caseSensitive: false,
  );

  static final RegExp _ipv4 = RegExp(
    r'''\b(?:25[0-5]|2[0-4]\d|1?\d?\d)(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){3}(?::\d{1,5})?(?:/[^\s"'<>，。；）】]*)?''',
  );

  static final RegExp _bracketedIpv6 = RegExp(
    r'''\[[0-9A-Fa-f:]{2,}\](?::\d{1,5})?(?:/[^\s"'<>，。；）】]*)?''',
  );

  static final RegExp _localhost = RegExp(
    r'''\blocalhost(?::\d{1,5})?(?:/[^\s"'<>，。；）】]*)?''',
    caseSensitive: false,
  );

  static final RegExp _queryParam = RegExp(
    r'''([?&])[A-Za-z0-9_.~%+-]+=[^\s&"'<>，。；）】]*''',
    caseSensitive: false,
  );

  static final RegExp _pathQuery = RegExp(
    r'''([A-Za-z0-9_./-]+)\?([A-Za-z0-9_.%&+=~-]+)''',
    caseSensitive: false,
  );

  static final RegExp _authorizationScheme = RegExp(
    r'''\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]+''',
    caseSensitive: false,
  );

  static final RegExp _jwt = RegExp(
    r'''\beyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}\b''',
  );

  static final RegExp _prefixedToken = RegExp(
    r'''\b(?:sk|pk|ak|key|token)[-_][A-Za-z0-9_-]{8,}\b''',
    caseSensitive: false,
  );

  static final RegExp _longHex = RegExp(r'''\b[A-Fa-f0-9]{32,}\b''');

  static final RegExp _longBase64 = RegExp(
    r'''\b[A-Za-z0-9+/]{40,}={0,2}\b''',
  );

  static final RegExp _email = RegExp(
    r'''[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}''',
  );

  static final RegExp _keyValue = RegExp(
    r'''(?:\b)([A-Za-z_][A-Za-z0-9_.-]*)("?)\s*([:=])\s*(?:"[^"]*"|'[^']*'|[^\s,;&}\]\)]+)''',
  );

  static final RegExp _windowsDrivePath = RegExp(
    r'''\b[A-Z]:[\\/][^\r\n"'<>|，。；）】]+''',
    caseSensitive: false,
  );

  static final RegExp _uncPath = RegExp(
    r'''\\\\[^\s\\/"'<>|，。；）】]+\\[^\r\n"'<>|，。；）】]*''',
  );

  static final RegExp _unixPath = RegExp(
    r'''(^|[\s"'=(\[{:：，。；.])(/(?:Users|home|root|var|tmp|private|Library|Volumes|Applications|System|opt|etc|usr|data|storage|sdcard|mnt|run|proc|dev|boot|srv|media|Downloads)/[^\r\n"'<>|，。；）】]*)''',
  );

  static final RegExp _homePath = RegExp(
    r'''(^|[\s"'=(\[{:：，。；])(~/[^\r\n"'<>|，。；）】]*)''',
  );

  static final RegExp _androidPath = RegExp(
    r'''(^|[\s"'=(\[{:：，。；])((?:Android|DCIM|Movies|Download|Downloads|Documents)/[^\r\n"'<>|，。；）】]*)''',
    caseSensitive: false,
  );

  /// 清理任意诊断文本，返回只含安全内容的字符串。
  static String sanitize(String text) {
    if (text.isEmpty) return text;
    var value = text;

    value = value.replaceAllMapped(_sensitiveHeader, (match) {
      final name = match[1]!.toLowerCase();
      return '$name: $redacted';
    });

    value = value.replaceAll(_url, linkRedacted);
    value = value.replaceAllMapped(
      _protocolRelative,
      (match) => '${match[1]}$linkRedacted',
    );
    // Replace the full email before matching its domain on its own.
    value = value.replaceAll(_email, redacted);
    value = value.replaceAll(_bareHost, linkRedacted);
    value = value.replaceAll(_ipv4, linkRedacted);
    value = value.replaceAll(_bracketedIpv6, linkRedacted);
    value = value.replaceAll(_localhost, linkRedacted);
    value = value.replaceAllMapped(
      _queryParam,
      (match) => '${match[1]}$redacted',
    );
    value = value.replaceAllMapped(
      _pathQuery,
      (match) => '${match[1]}?$redacted',
    );

    value = value.replaceAllMapped(
      _authorizationScheme,
      (match) => '${match[1]} $redacted',
    );
    value = value.replaceAll(_jwt, tokenRedacted);
    value = value.replaceAll(_prefixedToken, tokenRedacted);
    value = value.replaceAll(_longHex, tokenRedacted);
    value = value.replaceAll(_longBase64, tokenRedacted);
    value = value.replaceAllMapped(_keyValue, (match) {
      final key = match[1]!;
      if (!_isSensitiveKey(key)) return match[0]!;
      final separator = match[3]!;
      final quote = match[2]!;
      return '$key$quote$separator $redacted';
    });

    value = value.replaceAll(_windowsDrivePath, localPathRedacted);
    value = value.replaceAll(_uncPath, localPathRedacted);
    value = value.replaceAllMapped(
      _unixPath,
      (match) => '${match[1]}$localPathRedacted',
    );
    value = value.replaceAllMapped(
      _homePath,
      (match) => '${match[1]}$localPathRedacted',
    );
    value = value.replaceAllMapped(
      _androidPath,
      (match) => '${match[1]}$localPathRedacted',
    );

    return value;
  }

  static bool _isSensitiveKey(String key) {
    final normalized = key.toLowerCase().replaceAll(
      RegExp(r'''[^a-z0-9]'''),
      '',
    );
    if (_sensitiveKeys.contains(normalized)) return true;
    for (final fragment in _sensitiveKeyFragments) {
      if (normalized.contains(fragment)) return true;
    }
    for (final suffix in _sensitiveKeySuffixes) {
      if (normalized.endsWith(suffix)) return true;
    }
    return false;
  }
}
