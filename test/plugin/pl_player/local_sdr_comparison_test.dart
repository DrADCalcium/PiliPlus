import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/plugin/pl_player/output/system_input.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dv_fixture.dart';

List<int> _track({int? transfer, String codec = 'avc1'}) {
  List<int> box(String type, List<int> payload) => [
    ...(ByteData(4)..setUint32(0, payload.length + 8)).buffer.asUint8List(),
    ...type.codeUnits,
    ...payload,
  ];
  final entry = box(codec, [
    ...List.filled(78, 0),
    if (transfer != null)
      ...box('colr', [...'nclx'.codeUnits, 0, 1, 0, transfer, 0, 1, 0]),
  ]);
  var data = box('stsd', [0, 0, 0, 0, 0, 0, 0, 1, ...entry]);
  for (final name in ['stbl', 'minf', 'mdia', 'trak', 'moov']) {
    data = box(name, data);
  }
  return data;
}

void main() {
  late Directory temp;
  late File file;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('sdr_comparison_');
    file = File('${temp.path}/private-name.mp4');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test(
    'accepts explicit SDR and keeps the local path out of diagnostics',
    () async {
      await file.writeAsBytes(_track(transfer: 1));
      final input = (await LocalSystemInput.trySdrComparison(file.path))!;
      expect(input.sdrFormat, VideoDecodeFormatType.AVC);
      expect(input.channelArguments, {'path': file.path});
      expect(input.isLocalVerification, isTrue);
      expect(input.label, isNot(contains('private-name')));
      await input.dispose();
      expect(() => input.channelArguments, throwsStateError);
    },
  );

  test(
    'missing, malformed, HDR, DV and unsupported samples stay on mpv',
    () async {
      expect(await LocalSystemInput.trySdrComparison(file.path), isNull);
      for (final sample in [
        [0, 1, 2],
        _track(),
        _track(transfer: 2),
        _track(transfer: 16),
        _track(transfer: 18),
        _track(transfer: 1, codec: 'av01'),
        initSegment(
          configProfile: 8,
          compatibility: 2,
          transfer: 1,
          sps: hlgSps(),
        ),
      ]) {
        await file.writeAsBytes(sample);
        expect(await LocalSystemInput.trySdrComparison(file.path), isNull);
      }
      final split = File('${temp.path}/video.m4s');
      await split.writeAsBytes(_track(transfer: 1));
      expect(await LocalSystemInput.trySdrComparison(split.path), isNull);
    },
  );
}
