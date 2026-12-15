import 'package:PiliPlus/plugin/pl_player/output/subtitle_clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SubtitleDocument', () {
    test('按时间区间取词并处理重叠与终点排除', () {
      const source = '''
WEBVTT

00:00:01.000 --> 00:00:03.500
第一行
第二行

cue-2
00:00:03.000 --> 00:00:05.000 align:center
<i>重叠</i>
''';
      final document = SubtitleDocument.parse(source);
      expect(document.cues, hasLength(2));
      expect(document.isEmpty, isFalse);
      expect(document.textAt(const Duration(milliseconds: 999)), isNull);
      expect(document.textAt(const Duration(seconds: 1)), '第一行\n第二行');
      expect(
        document.textAt(const Duration(milliseconds: 3200)),
        '第一行\n第二行\n重叠',
      );
      expect(document.textAt(const Duration(milliseconds: 3500)), '重叠');
      expect(document.textAt(const Duration(seconds: 5)), isNull);
    });

    test('解析 SRT 逗号毫秒并保留空隙', () {
      const source = '''
1
00:00:01,250 --> 00:00:02,000
甲

2
00:00:04,000 --> 00:00:05,000
乙
''';
      final document = SubtitleDocument.parse(source);
      expect(
        document.textAt(const Duration(milliseconds: 1250)),
        '甲',
      );
      expect(document.textAt(const Duration(seconds: 3)), isNull);
      expect(document.textAt(const Duration(seconds: 4)), '乙');
      expect(document.textAt(const Duration(seconds: 5)), isNull);
    });

    test('解析 JSON 正文与毫秒边界', () {
      const source =
          '{"body":[{"from":1.5,"to":2.25,"content":" 你好 "},'
          '{"from":2.0,"to":3.0,"content":"世界"}]}';
      final document = SubtitleDocument.parse(source);
      expect(document.textAt(const Duration(milliseconds: 1500)), '你好');
      expect(
        document.textAt(const Duration(milliseconds: 2100)),
        '你好\n世界',
      );
      expect(document.textAt(const Duration(milliseconds: 2250)), '世界');
      expect(document.textAt(const Duration(seconds: 3)), isNull);
    });

    test('清理标记并支持小时时间码', () {
      const source = '''
00:00:00.000 --> 00:00:01.000
{\\an8}<b>上方</b><br>第二行&amp;更多

01:02:03.004 --> 01:02:04.000
<c.color>后段</c>
''';
      final document = SubtitleDocument.parse(source);
      expect(
        document.textAt(const Duration(milliseconds: 500)),
        '上方\n第二行&更多',
      );
      expect(
        document.textAt(
          const Duration(hours: 1, minutes: 2, seconds: 3, milliseconds: 4),
        ),
        '后段',
      );
    });

    test('空文本与无效时间不产生字幕段', () {
      expect(SubtitleDocument.parse('').isEmpty, isTrue);
      expect(SubtitleDocument.parse('WEBVTT\n\n仅标题').isEmpty, isTrue);
      const invalid = '''
00:00:02.000 --> 00:00:01.000
倒序
''';
      expect(SubtitleDocument.parse(invalid).isEmpty, isTrue);
    });

    test('大量不连续字幕也能直接查找', () {
      String timecode(int seconds, int millis) {
        final minutes = seconds ~/ 60;
        final remainder = seconds % 60;
        return '00:${minutes.toString().padLeft(2, '0')}:'
            '${remainder.toString().padLeft(2, '0')}.'
            '${millis.toString().padLeft(3, '0')}';
      }

      final buffer = StringBuffer('WEBVTT\n\n');
      for (var i = 0; i < 200; i++) {
        buffer
          ..writeln(
            '${timecode(i * 2, 0)} --> ${timecode(i * 2 + 1, 500)}',
          )
          ..writeln('cue $i')
          ..writeln();
      }
      final document = SubtitleDocument.parse(buffer.toString());
      expect(
        document.textAt(const Duration(seconds: 199, milliseconds: 400)),
        'cue 99',
      );
      expect(
        document.textAt(const Duration(seconds: 199, milliseconds: 700)),
        isNull,
      );
      expect(
        document.textAt(const Duration(seconds: 399, milliseconds: 400)),
        'cue 199',
      );
    });
  });

  group('SubtitleClock', () {
    test('按倍速外推、偏移并支持暂停与 seek 对时', () {
      var now = Duration.zero;
      final clock = SubtitleClock(now: () => now)
        ..sync(const Duration(seconds: 10), playing: true, rate: 2);
      now += const Duration(milliseconds: 500);
      expect(clock.mediaPosition, const Duration(seconds: 11));

      clock.setOffset(const Duration(seconds: 1));
      expect(clock.subtitlePosition, const Duration(seconds: 10));

      clock.setRate(0.5);
      now += const Duration(seconds: 1);
      expect(
        clock.mediaPosition,
        const Duration(seconds: 11, milliseconds: 500),
      );

      clock.setPlaying(false);
      now += const Duration(seconds: 10);
      expect(
        clock.mediaPosition,
        const Duration(seconds: 11, milliseconds: 500),
      );

      clock.setPlaying(true);
      now += const Duration(seconds: 2);
      expect(
        clock.mediaPosition,
        const Duration(seconds: 12, milliseconds: 500),
      );

      clock.setOffset(const Duration(seconds: -2));
      expect(
        clock.subtitlePosition,
        const Duration(seconds: 14, milliseconds: 500),
      );

      // 前后跳都由真实位置直接对时，不依赖上一段连续播放。
      clock.sync(const Duration(milliseconds: 3200), playing: true, rate: 1);
      now += const Duration(milliseconds: 100);
      expect(
        clock.mediaPosition,
        const Duration(seconds: 3, milliseconds: 300),
      );
      clock.sync(const Duration(milliseconds: 500));
      expect(clock.mediaPosition, const Duration(milliseconds: 500));
    });

    test('忽略非法倍速', () {
      final clock = SubtitleClock(now: () => Duration.zero)
        ..sync(const Duration(seconds: 5), playing: true, rate: 2)
        ..setRate(0)
        ..setRate(double.nan)
        ..setRate(-1);
      expect(clock.rate, 2);
    });
  });
}
