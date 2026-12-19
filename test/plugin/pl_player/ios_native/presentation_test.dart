import 'package:PiliPlus/pages/danmaku/danmaku_model.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/danmaku.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/presentation.dart';
import 'package:PiliPlus/plugin/pl_player/output/subtitle_clock.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show SubtitleViewConfiguration;

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const first = MethodChannel('piliplus/player-hud/1');
  const second = MethodChannel('piliplus/player-hud/2');
  final commands = <MethodCall>[];
  late IosPresentation hud;
  late IosDanmaku dm;
  var time = 0;
  Iterable<Map> values(String name) =>
      commands.where((v) => v.method == name).map((e) => e.arguments as Map);
  List<Map> getBatch() =>
      values('messages')
          .expand((e) => (e['batch'] as List).cast<Map>())
          .toList();
  void setup({bool live = false}) {
    time = 0;
    commands.clear();
    for (final channel in [first, second]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        commands.add(call);
        return switch (call.method) {
          'hit' => {'id': 1, 'x': 32.0, 'y': 5.0, 'w': 50.0, 'h': 22.0},
          'stats' => {
            'lanes': 12,
            'ids': [1, 3],
          },
          _ => true,
        };
      });
    }
    hud = IosPresentation(
      engine: -1,
      viewport: 2,
      live: live,
      interactive: false,
      onAction: (_, _) => null,
    );
    dm = IosDanmaku(hud, () => 2, () => time);
    hud.onAttach = dm.attach;
    dm.running(true);
    hud.attach(1);
  }

  tearDown(() {
    dm.dispose();
    hud.dispose();
    for (final channel in [first, second]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });
  test('lookahead fills every 100ms bucket, permits late data and rejects stale duplicates', () async {
    setup();
    final data = <int, List<Object>>{
      for (int i = 0; i < 61; i++) i * 100: [Object()],
    };
    final skipped = data[100]!.first;
    final late = data.remove(200)!;
    final extra = VideoDanmaku(id: 123, mid: 'm', like: 1);
    void feed(int now, {int seek = 0, bool force = false}) => dm.window<Object>(
      now: now,
      seek: seek,
      bucket: (v) => data[v],
      content: (v) =>
          identical(v, skipped) ? null : DmContent('message', extra: extra),
      force: force,
    );
    feed(0);
    expect(getBatch(), hasLength(49));
    feed(0, force: true);
    feed(130);
    expect(getBatch(), hasLength(49));
    data[200] = late;
    feed(155, force: true);
    feed(1000);
    final sent = getBatch();
    expect(sent, hasLength(60));
    expect(sent.map((e) => e['at']).toSet(), {...data.keys}..remove(100));
    expect(dm.input, 61);
    expect(dm.filtered, 1);
    expect(dm.submitted, 60);
    final hit = await dm.hit(const Offset(54, 15));
    expect(hit?.$1, 5);
    expect(hit?.$2.content.extra, same(extra));
    expect(await dm.snapshot(), hasLength(2));
    expect(dm.controller.trackCount, 12);
    final epoch = values('clear').last['epoch'] as int;
    feed(0, seek: 1);
    expect(values('clear').last['epoch'], greaterThan(epoch));
    expect(getBatch(), hasLength(110));
    expect(dm.message(1), isNull);
  });

  test('dense delivery respects batch bounds, type flags, speed and account actions', () {
    setup();
    const opt = DanmakuOption(
      duration: 4,
      staticDuration: 2,
      hideBottom: true,
      massiveMode: true,
      scrollFixedVelocity: true,
      static2Scroll: true,
      fontSize: 19.5,
      fontWeight: 6,
    );
    dm
      ..updateOption(opt)
      ..show(enabled: true, opacity: 0.72);
    final style = values('style').last;
    expect(style['duration'], 8);
    expect(style['still'], 4);
    expect(style['opacity'], 0.72);
    expect(style['hide'], ['bottom']);
    expect(style['fixed'], isTrue);
    expect(style['fallback'], isTrue);
    final rows = List.generate(825, (_) => Object());
    dm.window<Object>(
      now: 0,
      seek: 0,
      bucket: (v) => v == 0 ? rows : null,
      content: (_) =>
          DmContent('弹幕', isColorful: true, selfSend: true, count: 4),
    );
    expect(getBatch(), hasLength(825));
    expect(values('messages').map((v) => (v['batch'] as List).length), [
      256,
      256,
      256,
      57,
    ]);
    expect(getBatch().last, containsPair('vip', true));
    expect(getBatch().first, containsPair('own', true));
    dm.show(enabled: false, opacity: 0.72);
    expect(dm.add(DmContent('hidden')), isFalse);
    expect(dm.message(1), isNull);
  });

  test(
    'special comments retain motion and alpha separate from the cached image',
    () {
      setup();
      final item = SpecialDanmakuContentItem<DanmakuExtra>.fromList(
        const Color(0xffaabbcc),
        18,
        [
          0.25,
          0.5,
          '0.2-0.7',
          '3',
          'test',
          15,
          10,
          0.9,
          0.8,
          1000,
          200,
          'true',
          '',
          1,
        ],
      );
      final packed = IosDanmaku.encode(item, 9, 1500);
      expect(packed['type'], 'special');
      final motion = packed['motion'] as Map;
      expect(motion['delay'], 200);
      expect(motion['duration'], 3000);
      expect(motion['alpha'], 0.2);
      expect(motion['endAlpha'], 0.7);
      expect(motion['ease'], isTrue);
      expect(motion['matrix'], hasLength(16));
      expect(packed['color'], 0xffaabbcc);
    },
  );

  test('subtitle changes replay only the merged intervals and never replay actions', () {
    setup();
    final doc = SubtitleDocument.parse('''1
00:00:01,000 --> 00:00:03,000
first

2
00:00:02,000 --> 00:00:04,000
second''');
    void configure(int delay) => hud.subtitles(
      document: doc,
      external: true,
      config: const SubtitleViewConfiguration(),
      drag: true,
      delay: Duration(milliseconds: delay),
    );
    configure(0);
    configure(-350);
    hud.send('resumeMessage');
    expect(values('cues'), hasLength(1));
    expect(values('subtitle').last['delay'], -0.35);
    final intervals = values('cues').single['cues'] as List;
    expect(intervals, hasLength(3));
    expect(intervals[1], [2000000, 3000000, 'first\nsecond']);
    commands.clear();
    hud.attach(2);
    expect(values('cues').single['cues'], intervals);
    expect(values('resumeMessage'), isEmpty);
    hud
      ..dispose()
      ..attach(3);
    expect(hud.ready, isFalse);
  });

  testWidgets(
    'live chat coalesces short bursts and drops messages during pause',
    (tester) async {
      setup(live: true);
      for (var i = 0; i < 51; i++) {
        expect(dm.add(DmContent('live $i')), isTrue);
      }
      await tester.pump(const Duration(milliseconds: 18));
      expect(values('messages').single['immediate'], isTrue);
      expect(getBatch(), hasLength(51));
      dm.running(false);
      expect(dm.add(DmContent('during pause')), isFalse);
      dm.running(true);
      expect(dm.add(DmContent('new')), isTrue);
      dm.clear();
      await tester.pump(const Duration(milliseconds: 20));
      expect(getBatch(), hasLength(51));
    },
  );
}
