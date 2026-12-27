import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/ios_native/library.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/menu.dart';
import 'package:PiliPlus/plugin/pl_player/ios_native/presentation.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_control_type.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('piliplus/player-hud/23');
  final calls = <MethodCall>[];
  final replies = <Completer<Map>>[];
  late IosPresentation view;
  late IosMenu menu;
  Future<bool> open(List<IosMenuItem> items) => menu.show(
    '选项',
    items,
    accent: Colors.pink,
    background: Colors.white,
    foreground: Colors.black,
  );
  setUp(() {
    calls.clear();
    replies.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'panel') {
        final reply = Completer<Map>();
        replies.add(reply);
        return reply.future;
      }
      return true;
    });
    view = IosPresentation(
      engine: 10,
      viewport: 12,
      live: false,
      interactive: true,
      onAction: (_, _) => null,
    )..attach(23);
    menu = IosMenu(view);
  });
  test(
    'live more menu keeps route, diagnostics and current volume in order',
    () async {
      final actions = <String>[];
      final items = iosLiveMenu(
        gain: 135,
        routes: () => actions.add('route'),
        diagnostics: () => actions.add('info'),
        volume: () => actions.add('gain'),
      );
      expect(items.map((row) => row.data['label']), [
        '切换路线',
        '播放信息',
        '播放器音量: 135%',
      ]);
      for (var i = 0; i < items.length; i++) {
        final chosen = open(items);
        replies.last.complete({'index': i});
        expect(await chosen, isTrue);
      }
      expect(actions, ['route', 'info', 'gain']);
    },
  );

  tearDown(() {
    menu.dispose();
    view.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('covers strip credentials and refuse untrusted thumbnail sources', () {
    expect(
      iosLibraryCover('//i0.hdslb.com/图.jpg?secret=a#tag'),
      'https://i0.hdslb.com/%E5%9B%BE.jpg',
    );
    for (final invalid in [
      'http://a.hdslb.com.site.test/a.jpg',
      'https://me@hdslb.com/a',
      'https://hdslb.com:8001/a',
      'file:///etc/a',
      'https://127.0.0.1/a',
    ]) {
      expect(iosLibraryCover(invalid), isNull);
    }
  });

  test(
    'selected part and playlist row dispatch exactly one original action',
    () async {
      final library = IosLibrary(view);
      final selected = <String>[];
      IosLibraryEntry row(String key) => IosLibraryEntry(
        key,
        open: () => selected.add(key),
        parts: [IosLibraryEntry('P1', open: () => selected.add('$key-P1'))],
      );
      Future<void> browse() => library.show(
        title: '合集',
        tabs: [
          IosLibraryTab('甲', [row('A')]),
          IosLibraryTab('乙', [row('B'), row('C')]),
        ],
        accent: Colors.pink,
        background: Colors.white,
        foreground: Colors.black,
      );
      final first = browse();
      final second = browse();
      replies.first.complete({
        'index': 0,
        'phase': 'open',
        'tab': 0,
        'revision': 0,
      });
      replies.last.complete({
        'index': 1,
        'phase': 'part',
        'tab': 1,
        'part': 0,
        'revision': 0,
      });
      await Future.wait([first, second]);
      expect(selected, ['C-P1']);
      final canceled = browse();
      library.dispose();
      replies.last.complete({
        'index': 1,
        'phase': 'open',
        'tab': 1,
        'revision': 0,
      });
      await canceled;
      expect(selected, ['C-P1']);
    },
  );

  test(
    'a prepend invalidates old indices and coalesces overlapping loads',
    () async {
      final library = IosLibrary(view);
      var loads = 0;
      final selected = <String>[];
      IosLibraryEntry row(String key) =>
          IosLibraryEntry(key, open: () => selected.add(key));
      for (final version in [0, 1]) {
        final browse = library.show(
          title: '列表',
          tabs: [
            IosLibraryTab('', [row('B')]),
          ],
          accent: Colors.pink,
          background: Colors.white,
          foreground: Colors.black,
          load: (previous) async {
            loads++;
            return [row('A'), row('B')];
          },
          previous: true,
        );
        final serial = calls.last.arguments['request'];
        final more = {'library': 'previous', 'request': serial, 'revision': 0};
        await Future.wait([library.change(more), library.change(more)]);
        expect(calls.last.method, 'libraryUpdate');
        expect(calls.last.arguments['inserted'], 1);
        await library.change(more);
        replies.last.complete({
          'index': 0,
          'phase': 'open',
          'tab': 0,
          'revision': version,
        });
        await browse;
      }
      expect(loads, 2);
      expect(selected, ['A']);
      library.dispose();
    },
  );

  test(
    'Rank sections coalesce requests and never select a stale author',
    () async {
      final library = IosLibrary(view);
      final selected = <String>[];
      final pending = <Completer<IosLibraryTab?>>[];
      IosLibraryTab group(String name) => IosLibraryTab(name, [
        IosLibraryEntry(name, open: () => selected.add(name)),
      ], more: true);
      for (final version in [1, 2]) {
        pending.clear();
        final browse = library.show(
          title: '贡献榜',
          kind: IosLibraryKind.rank,
          tabs: const [IosLibraryTab('在线', []), IosLibraryTab('日榜', [])],
          accent: Colors.pink,
          foreground: Colors.black,
          background: Colors.white,
          fetch: (index, next) {
            final reply = Completer<IosLibraryTab?>();
            pending.add(reply);
            return reply.future;
          },
        );
        final serial = calls.last.arguments['request'];
        Future<void> load(int index, [int v = 0]) => library.change({
          'library': 'section',
          'index': index,
          'request': serial,
          'sectionVersion': v,
        });
        final first = load(0);
        await load(0);
        await load(3);
        final second = load(1);
        expect(pending, hasLength(2));
        pending.last.complete(group('day'));
        await second;
        expect(calls.last.arguments['section'], 1);
        pending.first.complete(group('online'));
        await first;
        expect(calls.last.arguments['section'], 0);
        await load(1);
        expect(pending, hasLength(2));
        final refresh = load(1, 1);
        pending.last.complete(group('updated'));
        await refresh;
        final late = load(0, 1);
        replies.last.complete({
          'index': 0,
          'phase': 'open',
          'tab': 1,
          'revision': 0,
          'sectionVersion': version,
        });
        await browse;
        final count = calls.length;
        pending.last.complete(group('late'));
        await late;
        expect(calls, hasLength(count));
      }
      expect(selected, ['updated']);
      library.dispose();
    },
  );

  test('Inline action is exclusive and validates the button index', () async {
    final events = <String>[];
    for (final i in [1, 2, -1, 0]) {
      final sheet = open([
        IosMenuItem(
          '投票',
          tap: () => events.add('vote'),
          buttons: [
            IosMenuItem('跳转', tap: () => events.add('seek')),
            IosMenuItem(
              '禁用',
              enabled: false,
              tap: () => events.add('disabled'),
            ),
          ],
        ),
      ]);
      replies.last.complete({'phase': 'button', 'button': i, 'index': 0});
      expect(await sheet, i == 0);
    }
    expect(events, ['seek']);
  });

  test('Downloads remain scoped to the open sheet and queued part', () async {
    final library = IosLibrary(view);
    var clicks = 0;
    var quality = 1;
    final configuration = IosDownloadOptions(
      describe: () => {'quality': quality},
      configure: (key, i) {
        if (key == 'quality') quality = i;
      },
    );
    final sheet = library.show(
      title: '缓存',
      tabs: [
        IosLibraryTab('', [
          IosLibraryEntry(
            '合集',
            open: null,
            parts: [
              IosLibraryEntry(
                'P1',
                downloaded: () => clicks > 0,
                open: () => clicks++,
              ),
            ],
          ),
        ]),
      ],
      accent: Colors.pink,
      background: Colors.white,
      foreground: Colors.black,
      downloads: configuration,
    );
    final data = {
      'library': 'download',
      'request': calls.last.arguments['request'],
      'index': 0,
    };
    await library.change({...data, 'action': 'quality', 'index': 3});
    expect(quality, 3);
    await library.change({...data, 'action': 'part', 'part': 1});
    expect(clicks, 0);
    final action = {...data, 'action': 'part', 'part': 0};
    await library.change(action);
    await library.change(action);
    expect(clicks, 1);
    expect(calls.last.arguments['entry']['parts'].first['downloaded'], true);
    replies.last.complete({'index': -1});
    await sheet;
    await library.change({...data, 'action': 'quality', 'index': 0});
    expect(quality, 3);
    library.dispose();
  });

  test('bottom bar order uses all 14 actions at the 500 point breakpoint', () {
    for (final width in [499.0, 500.0, 501.0]) {
      for (final full in [false, true]) {
        final expanded = width >= 500 || full;
        final order = bottomControlOrder(
          file: false,
          season: true,
          chart: true,
          anime: true,
          chapters: true,
          fullScreen: full,
          desktopPip: false,
          width: width,
        );
        expect(order.left.map((e) => e.name), [
          'playOrPause',
          'time',
          'pre',
          'next',
        ]);
        expect(order.right.map((e) => e.name), [
          'dmChart',
          'superResolution',
          'viewPoints',
          'episode',
          if (expanded) 'fit',
          'aiTranslate',
          'subtitle',
          'speed',
          if (expanded) 'qa',
          'fullscreen',
        ]);
        if (expanded) {
          expect({
            ...order.left,
            ...order.right,
          }, BottomControlType.values.toSet());
        }
      }
    }
  });
  test('local playback and desktop PiP keep the original exclusions', () {
    final order = bottomControlOrder(
      file: true,
      season: false,
      chart: true,
      anime: false,
      chapters: false,
      fullScreen: false,
      desktopPip: true,
      width: 320,
    );
    expect(order.left.map((e) => e.name), [
      'playOrPause',
      'time',
      'pre',
      'next',
    ]);
    expect(order.right.map((e) => e.name), ['fit', 'subtitle', 'speed']);
  });
  test('central drags are immediate and an edge is reserved on all sides', () {
    var size = const Size(320, 192);
    final arena = IosPlayerGestureArena(() => size);
    bool accepts(int x, int y) => arena.isPointerAllowed(
      PointerDownEvent(position: Offset(x.toDouble(), y.toDouble())),
    );
    expect(accepts(25, 25), isTrue);
    expect(accepts(294, 167), isTrue);
    expect(accepts(24, 81), isFalse);
    expect(accepts(150, 19), isFalse);
    expect(accepts(296, 100), isFalse);
    expect(accepts(140, 168), isFalse);
    size = const Size(180, 300);
    expect(accepts(225, 98), isFalse);
    arena.dispose();
  });
  test('equivalent descriptors do not resend state on a rebuild', () {
    for (var i = 0; i < 5; i++) {
      view.set('controls', {
        'top': {
          'right': [iosButton('playOrPause', '播放', icon: Icons.play_arrow)],
        },
      });
    }
    expect(calls, hasLength(1));
    view.set('controls', {
      'top': {
        'right': [iosButton('playOrPause', '暂停', icon: Icons.pause)],
      },
    });
    expect(calls, hasLength(2));
  });
  test(
    'live notes detach on dismiss and ignore updates for a replaced panel',
    () async {
      final speed = ValueNotifier<String?>(null);
      final pending = open([IosMenuItem('CDN', liveNote: speed)]);
      speed.value = '2 MB/s';
      expect(calls.last.method, 'panelNote');
      expect(calls.last.arguments, {
        'request': 1,
        'index': 0,
        'note': '2 MB/s',
      });
      menu.close();
      speed.value = '4 MB/s';
      expect(calls.last.method, 'closePanel');
      replies.single.complete({'index': 0});
      expect(await pending, isFalse);
      speed.dispose();
    },
  );

  test('grouped danmaku options keep the original indices and theme', () async {
    final toggles = <String>[];
    final request = menu.show(
      '弹幕设置',
      [
        IosMenuItem(
          '管理',
          placement: .sliderAction,
          tap: () => toggles.add('管理'),
        ),
        IosMenuItem.toggle(
          '顶部',
          false,
          (_) => toggles.add('顶部'),
          chipGroup: '按类型屏蔽',
        ),
        IosMenuItem.toggle(
          '底部',
          false,
          (v) => toggles.add('底部 $v'),
          chipGroup: '按类型屏蔽',
        ),
        IosMenuItem.toggle(
          '彩色',
          false,
          (_) => toggles.add('彩色'),
          chipGroup: '其他',
          enabled: false,
        ),
      ],
      layout: .sliders,
      theme: {'font14': 17.5},
      accent: Colors.pink,
      foreground: Colors.white,
      background: Colors.black,
    );
    final args = calls.single.arguments as Map;
    final rows = args['rows'] as List;
    expect(args['layout'], 'sliders');
    expect(args['theme'], {'font14': 17.5});
    expect(rows.first['placement'], 'sliderAction');
    expect(rows[1]['chipGroup'], '按类型屏蔽');
    expect(rows[2]['chipGroup'], '按类型屏蔽');
    expect(rows[3]['chipGroup'], '其他');
    for (final i in [2, 3, -1, 4]) {
      menu.change({
        'request': args['request'],
        'index': i,
        'value': true,
        'ended': true,
      });
    }
    replies.single.complete({'index': 0});
    expect(await request, isTrue);
    menu.change({'request': args['request'], 'index': 1, 'value': true});
    expect(toggles, ['底部 true', '管理']);
  });

  test(
    'detailed quality sends format and only permits an explicit retry',
    () async {
      var retries = 0;
      final request = menu.show(
        '选择画质',
        [
          IosMenuItem('说明', placement: .titleInfo),
          IosMenuItem(
            '1080P',
            trailing: 'dash',
            selected: true,
            allowReselect: true,
            tap: () => retries++,
          ),
          IosMenuItem('720P', trailing: 'flv'),
        ],
        layout: .choices,
        accent: Colors.pink,
        foreground: Colors.white,
        background: Colors.black,
      );
      final args = calls.single.arguments as Map;
      final rows = args['rows'] as List;
      expect(args['layout'], 'choices');
      expect(rows.first['placement'], 'titleInfo');
      expect(rows[1]['allowReselect'], isTrue);
      expect(rows[2]['trailing'], 'flv');
      expect(rows[2]['allowReselect'], isNull);
      replies.single.complete({'index': 1});
      expect(await request, isTrue);
      expect(retries, 1);
    },
  );

  test('gain changes commit only after a valid confirmation', () async {
    final applied = <double>[];
    Future<bool> gain() => menu.show(
      '播放器音量',
      [
        IosMenuItem.slider(
          '音量',
          100,
          min: 100,
          max: 300,
          step: 5,
          changed: applied.add,
        ),
      ],
      layout: .gain,
      accent: Colors.pink,
      background: Colors.white,
      foreground: Colors.black,
    );
    for (final result in [
      {'index': -1},
      {'index': 0, 'value': 140.0},
      {'index': 0, 'value': 305.0, 'phase': 'confirm'},
      {'index': 0, 'value': double.nan, 'phase': 'confirm'},
      {'index': 0, 'value': 145.0, 'phase': 'confirm'},
    ]) {
      final request = gain();
      final serial = (calls.last.arguments as Map)['request'];
      menu.change({
        'request': serial,
        'index': 0,
        'value': 175.0,
        'ended': true,
      });
      expect(applied, isEmpty);
      replies.last.complete(result);
      expect(await request, result['value'] == 145.0);
    }
    expect(applied, [145.0]);
  });

  test(
    'only explicitly persistent diagnostic actions may run in place',
    () async {
      final events = <String>[];
      final pending = menu.show(
        '播放信息',
        [
          IosMenuItem(
            '复制',
            placement: .footer,
            keepOpen: true,
            tap: () => events.add('复制'),
          ),
          IosMenuItem(
            '已禁用',
            keepOpen: true,
            enabled: false,
            tap: () => events.add('已禁用'),
          ),
          IosMenuItem('确定', placement: .footer, tap: () => events.add('关闭')),
        ],
        layout: .diagnostics,
        accent: Colors.pink,
        background: Colors.white,
        foreground: Colors.black,
      );
      void invoke(int index) =>
          menu.change({'phase': 'invoke', 'request': 1, 'index': index});
      for (final index in [0, 1, 2]) {
        invoke(index);
      }
      expect(events, ['复制']);
      expect(menu.shown, isTrue);
      replies.single.complete({'index': 2});
      expect(await pending, isTrue);
      invoke(0);
      expect(events, ['复制', '关闭']);
    },
  );

  test('a stale sheet or a disabled row cannot dispatch an action', () async {
    var tapped = 0;
    final first = open([IosMenuItem('选集', tap: () => tapped++)]);
    final second = open([
      IosMenuItem('不可用', enabled: false, tap: () => tapped++),
    ]);
    replies[0].complete({'index': 0});
    expect(await first, isFalse);
    expect(menu.shown, isTrue);
    replies[1].complete({'index': 0});
    expect(await second, isFalse);
    expect(tapped, 0);
    expect(menu.shown, isFalse);
  });
  test('slider captions, discrete indicators and continuous updates are independent', () {
    final values = <double>[];
    final time = IosMenuItem.slider(
      '滚动弹幕时长',
      7,
      min: 1,
      max: 50,
      step: 1,
      unit: ' 秒',
      indicatorUnit: '',
      changed: values.add,
    );
    final line = IosMenuItem.slider(
      '弹幕行高',
      1.6,
      min: 1,
      max: 3,
      step: 0.1,
      discrete: false,
      changed: values.add,
    );
    expect(time.data['unit'], ' 秒');
    expect(time.data['indicatorUnit'], isEmpty);
    expect(time.data.containsKey('discrete'), isFalse);
    expect(line.data['discrete'], isFalse);
    line.change!(1.8, false);
    expect(values, [1.8]);
  });
  test(
    'the correct slider commits once and a long press only calls hold',
    () async {
      final values = <double>[];
      final rows = [
        IosMenuItem.slider(
          '音量',
          50,
          min: 0,
          max: 100,
          step: 1,
          continuous: false,
          changed: values.add,
        ),
        IosMenuItem('收藏', tap: () => values.add(1), hold: () => values.add(2)),
      ];
      final result = open(rows);
      final change = {'index': 0, 'request': 1, 'value': 75.0};
      menu
        ..change(change)
        ..change({...change, 'ended': true, 'request': 0})
        ..change({...change, 'ended': true});
      replies.single.complete({'index': 1, 'phase': 'hold', 'offset': 100.0});
      expect(await result, isTrue);
      menu.change({...change, 'ended': true});
      expect(values, [75.0, 2.0]);
      final cancelled = open(rows);
      expect(calls.last.arguments['offset'], 100.0);
      menu.dispose();
      replies.last.complete({'index': 1});
      expect(await cancelled, isFalse);
      expect(values, [75.0, 2.0]);
    },
  );
}
