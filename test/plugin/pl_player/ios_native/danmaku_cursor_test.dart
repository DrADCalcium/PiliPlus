import 'package:PiliPlus/pages/danmaku/playback_cursor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DanmakuPlaybackCursor cursor;
  final events = <int>[];
  void position(int ms, {int session = 1, int seek = 0, bool fill = true}) =>
      cursor.advance(
        milliseconds: ms,
        session: session,
        seek: seek,
        fillGaps: fill,
        emit: events.add,
      );

  setUp(() {
    cursor = DanmakuPlaybackCursor();
    events.clear();
  });

  test('quarter-second AVPlayer updates visit every 100ms bucket once', () {
    for (final ms in [250, 252, 499, 300, 750, 1000]) {
      position(ms);
    }
    expect(events, List.generate(11, (i) => i * 100));
  });

  test(
    'seek, replacement, hidden intervals and large jumps have no backlog',
    () {
      position(5000);
      position(5300, seek: 1);
      position(5000, seek: 2);
      position(5300, session: 2);
      position(8400, session: 2);
      cursor.reset();
      position(8800, session: 2);
      expect(events, [5000, 5300, 5000, 5300, 8400, 8800]);
    },
  );

  test('other playback backends retain one bucket per update', () {
    position(250, fill: false);
    position(500, fill: false);
    position(530, fill: false);
    expect(events, [200, 500]);
  });
}
