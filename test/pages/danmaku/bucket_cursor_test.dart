import 'package:PiliPlus/pages/danmaku/bucket_cursor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DanmakuBucketCursor cursor;
  late List<int> delivered;
  late Set<int> pending;

  void tick(int milliseconds) => cursor.advance(milliseconds, (bucket) {
    if (pending.contains(bucket)) return false;
    delivered.add(bucket);
    return true;
  });

  setUp(() {
    cursor = DanmakuBucketCursor();
    delivered = [];
    pending = {};
  });

  test('250 ms 播放回调按顺序补齐时间桶并忽略逆序和重复回调', () {
    tick(1090);
    tick(1340);
    tick(1250);
    tick(1340);
    tick(1590);
    expect(delivered, [10, 11, 12, 13, 14, 15]);
  });

  test('2 倍速回调跨过 500 ms 的媒体时间', () {
    tick(1000);
    tick(1500);
    expect(delivered, [10, 11, 12, 13, 14, 15]);
  });

  test('分片加载后补发窗口内的弹幕，已处理的桶只访问一次', () {
    pending.addAll([3599, 3600]);
    tick(359900);
    tick(360100);
    expect(delivered, [3601]);
    pending.clear();
    tick(360125);
    tick(360190);
    expect(delivered, [3601, 3599, 3600]);
  });

  test('过期的桶与长时间跳跃不会倾倒旧弹幕', () {
    pending.add(10);
    tick(1000);
    tick(1700);
    pending.clear();
    tick(1900);
    tick(9000);
    expect(delivered, [11, 12, 13, 14, 15, 16, 17, 18, 19, 90]);
  });

  test('暂停和关闭后跳过期间的桶，seek 可从更早的位置重新开始', () {
    tick(1000);
    cursor.suspend();
    tick(1050);
    cursor.suspend();
    tick(1400);
    cursor.reset();
    tick(300);
    tick(550);
    expect(delivered, [10, 14, 3, 4, 5]);
  });
}
