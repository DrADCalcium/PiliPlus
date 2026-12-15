import 'package:PiliPlus/plugin/pl_player/hdr/diagnostics_sanitizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DiagnosticsSanitizer.sanitize', () {
    test('移除完整地址、查询参数、签名与令牌', () {
      const input =
          '地址 https://example.bilivideo.com/video.m4s'
          '?deadline=1700000000&sign=abc123&token=secretvalue 结束';
      final output = DiagnosticsSanitizer.sanitize(input);

      expect(output, contains(DiagnosticsSanitizer.linkRedacted));
      expect(output, contains('结束'));
      expect(output, isNot(contains('https')));
      expect(output, isNot(contains('example.bilivideo.com')));
      expect(output, isNot(contains('deadline')));
      expect(output, isNot(contains('sign=abc123')));
      expect(output, isNot(contains('secretvalue')));
    });

    test('移除相对地址中的查询参数', () {
      const input = '相对地址 /path/video?token=abc123&uid=987654&foo=bar 后续';
      final output = DiagnosticsSanitizer.sanitize(input);

      expect(output, contains('后续'));
      expect(output, isNot(contains('token')));
      expect(output, isNot(contains('uid')));
      expect(output, isNot(contains('abc123')));
      expect(output, isNot(contains('987654')));
      expect(output, isNot(contains('foo=bar')));
    });

    test('移除相对地址中没有键名的查询串', () {
      const input = '相对地址 /path/video?rawtoken123 后续';
      final output = DiagnosticsSanitizer.sanitize(input);

      expect(output, contains('后续'));
      expect(output, isNot(contains('rawtoken123')));
      expect(output, contains('?${DiagnosticsSanitizer.redacted}'));
    });

    test('移除 Cookie、Authorization 与 Bearer 凭据', () {
      const input =
          'Cookie: SESSDATA=secret1; bili_jct=secret2\n'
          'Authorization: Bearer bearerToken123\n'
          'CUSTOM token=abcdef123456';
      final output = DiagnosticsSanitizer.sanitize(input);

      expect(output, contains('cookie: ${DiagnosticsSanitizer.redacted}'));
      expect(
        output,
        contains('authorization: ${DiagnosticsSanitizer.redacted}'),
      );
      expect(output, isNot(contains('SESSDATA')));
      expect(output, isNot(contains('secret1')));
      expect(output, isNot(contains('secret2')));
      expect(output, isNot(contains('bearerToken123')));
      expect(output, isNot(contains('abcdef123456')));
    });

    test('按敏感键名移除用户标识与凭据', () {
      const input =
          'mid=12345678 uid=23456789 user_id=34567890 '
          'email=alice@example.com device_id=abcdef';
      final output = DiagnosticsSanitizer.sanitize(input);

      expect(output, isNot(contains('12345678')));
      expect(output, isNot(contains('23456789')));
      expect(output, isNot(contains('34567890')));
      expect(output, isNot(contains('alice@example.com')));
      expect(output, isNot(contains('abcdef')));
    });

    test('移除 Windows、UNC、Unix、用户目录与 Android 私有路径', () {
      const inputParts = [
        r'C:\Users\Alice\Videos\sample.mp4',
        r'\\NAS\share\secret.mp4',
        '/Users/alice/Library/Application Support/PiliPlus/secret.db',
        '~/Documents/key.txt',
        'file:///Users/alice/secret.mp4',
        'Android/data/com.example/files/cache.bin',
      ];
      final output = DiagnosticsSanitizer.sanitize(inputParts.join('\n'));

      expect(output, isNot(contains('Users')));
      expect(output, isNot(contains('Alice')));
      expect(output, isNot(contains('alice')));
      expect(output, isNot(contains('NAS')));
      expect(output, isNot(contains('secret.mp4')));
      expect(output, isNot(contains('key.txt')));
      expect(output, isNot(contains('Android/data')));
      expect(output, contains(DiagnosticsSanitizer.localPathRedacted));
    });

    test('移除长令牌、JWT 与邮箱但保留普通安全文本', () {
      const secretHex = '0123456789abcdef0123456789abcdef';
      const jwt =
          'eyJhbGciOiJIUzI1NiJ9.eyJtaWQiOjEyMzQ1Njc4fQ.signaturevalue';
      final output = DiagnosticsSanitizer.sanitize(
        'hex=$secretHex jwt=$jwt',
      );

      expect(output, isNot(contains(secretHex)));
      expect(output, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(output, isNot(contains('signaturevalue')));
    });

    test('隐藏独立邮箱、本机服务和请求头，保留播放结果', () {
      const input =
          'contact demo-private@example.com\n'
          '127.0.0.1:12345/private [::1]:12345/private localhost:12345/private\n'
          'X-Bili-Trace: example-trace\n'
          'hdr10 10 bit · outputTimeout';
      final output = DiagnosticsSanitizer.sanitize(input);
      for (final private in ['demo-private', '12345', '/private', 'example-trace']) {
        expect(output, isNot(contains(private)));
      }
      expect(output, contains('hdr10 10 bit · outputTimeout'));
    });

    test('保留白名单报告文本与良性键值', () {
      const input =
          '会话 3 · 轨道 请求 126 → 实际 125 · '
          'HDR10 PQ / BT.2020 · profile=8 · 回退原因 sourceUnavailable';
      final output = DiagnosticsSanitizer.sanitize(input);

      expect(output, input);
    });

    test('保留新增播放报告字段文本与失败尝试枚举', () {
      const input =
          '会话 3 · 尝试 3 · 最终候选 SDR 备用轨道 · '
          '打开耗时 1250 ms（单调时钟，已冻结，不含播放时长） · '
          '失败尝试 尝试 2 · 阶段 renewal（地址续期） · '
          '失败类型 network · 回退分类 sourceUnavailable';
      final output = DiagnosticsSanitizer.sanitize(input);

      expect(output, input);
    });
  });
}
