import 'package:PiliPlus/plugin/pl_player/output/ios_preroll.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show NativePlayer;

class _Player extends Fake implements NativePlayer {
  _Player({String mute = 'no'}) {
    fields['mute'] = mute;
    fields['pause'] = 'yes';
  }

  final fields = <String, String>{};
  final ops = <String>[];
  final reads = <String>[];
  final seeks = <Duration>[];
  bool refuseMute = false;
  void Function()? onSeek;
  bool missingFrameCounter = false;

  @override
  bool disposed = false;

  @override
  String getProperty(String property) {
    reads.add(property);
    if (missingFrameCounter && property == 'estimated-frame-number') {
      throw StateError('unavailable');
    }
    if (disposed) return '';
    return fields[property] ?? '';
  }

  @override
  void setProperty(String property, String value) {
    ops.add('$property=$value');
    if (disposed) return;
    if (property == 'mute' && value == 'yes' && refuseMute) return;
    fields[property] = value;
  }

  @override
  Future<void> seek(Duration duration, {bool synchronized = true}) async {
    ops.add('seek:${duration.inMilliseconds}');
    if (disposed) return;
    seeks.add(duration);
    onSeek?.call();
  }
}

void main() {
  const start = Duration(seconds: 5);

  IosPreroll build(
    _Player player, {
    bool Function()? isCurrent,
    bool live = false,
  }) {
    return IosPreroll(
      player,
      isCurrent: isCurrent ?? () => true,
      start: start,
      live: live,
    );
  }

  test('begin 先静音再取消暂停', () async {
    final player = _Player();
    final preroll = build(player);
    await preroll.begin();
    expect(preroll.started, isTrue);
    final muteIndex = player.ops.indexOf('mute=yes');
    final pauseIndex = player.ops.indexOf('pause=no');
    expect(muteIndex, greaterThanOrEqualTo(0));
    expect(pauseIndex, greaterThan(muteIndex));
    expect(player.fields['mute'], 'yes');
    expect(player.fields['pause'], 'no');
    await preroll.finish(restore: false);
  });

  test('finish 先暂停，再恢复进度和原静音状态', () async {
    final player = _Player();
    final preroll = build(player);
    await preroll.begin();
    player.ops.clear();
    player.seeks.clear();

    await preroll.finish(restore: true);
    expect(preroll.started, isFalse);
    final pauseIndex = player.ops.indexOf('pause=yes');
    final seekIndex = player.ops.indexWhere((op) => op.startsWith('seek:'));
    final muteIndex = player.ops.indexOf('mute=no');
    expect(pauseIndex, greaterThanOrEqualTo(0));
    expect(seekIndex, greaterThan(pauseIndex));
    expect(muteIndex, greaterThan(pauseIndex));
    expect(player.seeks, [start]);
    expect(player.fields['pause'], 'yes');
    expect(player.fields['mute'], 'no');
  });

  test('初始静音时 finish 后仍然静音', () async {
    final player = _Player(mute: 'yes');
    final preroll = build(player);
    await preroll.begin();
    expect(player.fields['mute'], 'yes');
    expect(preroll.started, isTrue);

    player.ops.clear();
    await preroll.finish(restore: true);
    expect(player.fields['mute'], 'yes');
    expect(player.ops, isNot(contains('mute=no')));
    expect(player.fields['pause'], 'yes');
  });

  test('直播不执行 seek', () async {
    final player = _Player();
    final preroll = build(player, live: true);
    await preroll.begin();
    expect(preroll.started, isTrue);
    await preroll.finish(restore: true);
    expect(preroll.started, isFalse);
    expect(player.seeks, isEmpty);
    expect(player.ops.where((op) => op.startsWith('seek:')), isEmpty);
  });

  test('finish 幂等', () async {
    final player = _Player();
    final preroll = build(player);
    await preroll.begin();
    await preroll.finish(restore: true);
    expect(preroll.started, isFalse);

    final opCount = player.ops.length;
    final seekCount = player.seeks.length;
    final fieldsBefore = Map<String, String>.of(player.fields);
    await preroll.finish(restore: true);
    await preroll.finish(restore: false);

    expect(player.ops.length, opCount);
    expect(player.seeks.length, seekCount);
    expect(player.fields, fieldsBefore);
    expect(preroll.started, isFalse);
  });

  test('无法静音时不能提前取消暂停', () async {
    final player = _Player()..refuseMute = true;
    final preroll = build(player);
    await expectLater(preroll.begin(), throwsStateError);
    expect(preroll.started, isFalse);
    expect(player.ops, isNot(contains('pause=no')));
    expect(player.fields['pause'], 'yes');
    expect(player.fields['mute'], 'no');
  });

  test('finish restore=false 保持暂停和静音', () async {
    final player = _Player();
    final preroll = build(player);
    await preroll.begin();
    player.ops.clear();
    player.seeks.clear();

    await preroll.finish(restore: false);
    expect(preroll.started, isFalse);
    expect(player.ops, contains('pause=yes'));
    expect(player.fields['pause'], 'yes');
    expect(player.fields['mute'], 'yes');
    expect(player.seeks, isEmpty);
  });

  test('过期后 begin 不操作播放器', () async {
    final player = _Player();
    final preroll = build(player, isCurrent: () => false);
    await expectLater(preroll.begin(), throwsStateError);
    expect(preroll.started, isFalse);
    expect(player.reads, isEmpty);
    expect(player.ops, isEmpty);
    expect(player.seeks, isEmpty);
    expect(player.fields['pause'], 'yes');
    expect(player.fields['mute'], 'no');
  });

  test('过期后 finish 不操作播放器', () async {
    var current = true;
    final player = _Player();
    final preroll = build(player, isCurrent: () => current);
    await preroll.begin();
    expect(preroll.started, isTrue);

    current = false;
    player.ops.clear();
    player.reads.clear();
    player.seeks.clear();
    final fieldsBefore = Map<String, String>.of(player.fields);
    await expectLater(preroll.finish(restore: true), throwsStateError);
    expect(player.reads, isEmpty);
    expect(player.ops, isEmpty);
    expect(player.seeks, isEmpty);
    expect(player.fields, fieldsBefore);
  });

  test('播放器已销毁后不操作播放器', () async {
    final player = _Player()..disposed = true;
    final preroll = build(player);
    await expectLater(preroll.begin(), throwsStateError);
    await preroll.finish(restore: true);
    expect(preroll.started, isFalse);
    expect(player.reads, isEmpty);
    expect(player.ops, isEmpty);
    expect(player.seeks, isEmpty);
  });

  testWidgets('图层查询迟迟未返回时仍按时暂停且保持静音', (tester) async {
    final player = _Player();
    final preroll = build(player);
    await preroll.begin();
    await tester.pump(IosPreroll.maxAdvance);
    expect(player.fields['pause'], 'yes');
    expect(player.fields['mute'], 'yes');
    expect(player.seeks, isEmpty);
    await preroll.finish(restore: true);
    expect(player.seeks, [start]);
    expect(player.fields['mute'], 'no');
    expect(player.ops.where((op) => op == 'pause=no'), hasLength(1));
  });

  test('定位期间被新会话替换时不得恢复旧播放器声音', () async {
    var current = true;
    final player = _Player()..onSeek = () => current = false;
    final preroll = build(player, isCurrent: () => current);
    await preroll.begin();
    await expectLater(preroll.finish(restore: true), throwsStateError);
    expect(player.fields['pause'], 'yes');
    expect(player.fields['mute'], 'yes');
    expect(player.ops, isNot(contains('mute=no')));
  });

  test('可选帧计数不可读时仍可静音推进和恢复', () async {
    final player = _Player()..missingFrameCounter = true;
    final preroll = build(player);
    await preroll.begin();
    await preroll.finish(restore: true);
    expect(preroll.report, contains('estimated-frame-number=未知'));
    expect(player.fields['pause'], 'yes');
    expect(player.fields['mute'], 'no');
  });
}
