import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AVPlayer startup can build log metadata without initializing mpv', () {
    final parameters = app.startupLogParameters(useMediaKit: false);

    expect(parameters['Commit Hash'], BuildConfig.commitHash);
    expect(parameters['Build Time'], isA<String>());
    expect(parameters.keys, isNot(contains('MPV Api Version')));
  });
}
