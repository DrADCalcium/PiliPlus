import 'package:PiliPlus/plugin/pl_player/ios_native/viewport.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('piliplus/viewport');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'mask precedes the first frame and reattaches with the latest state',
    () async {
      final viewport = IosViewport()..startup(visible: false);
      expect(viewport.arguments, {'viewport': viewport.id});
      viewport.startup(visible: true, edr: true, probe: true, seconds: 4);
      expect(calls, isEmpty);
      final initial = viewport.arguments['startup'] as Map;
      expect(initial['edr'], isTrue);
      expect(initial['probe'], isTrue);
      expect(initial['seconds'], 4);
      viewport
        ..attach()
        ..startup(visible: true, edr: true, probe: true, seconds: 4)
        ..startup(visible: false)
        ..attach();
      await Future<void>.delayed(Duration.zero);
      expect(calls.map((c) => c.method), ['startup', 'startup', 'startup']);
      expect(calls.map((c) => c.arguments['visible']), [true, false, false]);
      expect(viewport.arguments['startup'], {'visible': false});
      expect(initial['visible'], isTrue);
    },
  );
}
