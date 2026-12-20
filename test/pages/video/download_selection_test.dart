import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models_new/video/video_detail/episode.dart';
import 'package:PiliPlus/models_new/video/video_detail/page.dart';
import 'package:PiliPlus/pages/video/download_panel/view.dart';
import 'package:PiliPlus/services/download/download_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _Queue extends Fake implements DownloadService {
  final work = <({int? cid, VideoQuality video, AudioQuality audio})>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #downloadVideo) {
      return super.noSuchMethod(invocation);
    }
    final args = invocation.namedArguments;
    work.add((
      cid: (args[#page] as Part).cid,
      video: args[#videoQuality] as VideoQuality,
      audio: args[#audioQuality] as AudioQuality,
    ));
    return null;
  }
}

void main() {
  test('Cached first part does not hide remaining parts or change quality', () {
    final queue = _Queue();
    final pages = [Part(cid: 1), Part(cid: 2), Part(cid: 3)];
    final video = VideoQuality.values.last;
    final audio = AudioQuality.values.last;
    final selection =
        VideoDownloads(
            service: queue,
            index: 0,
            episodes: [EpisodeItem(cid: 1, pages: pages)],
            cidSet: {1},
            initialVideo: video,
            initialAudio: audio,
          )
          ..enqueueAll()
          ..enqueueAll();
    expect(queue.work, [
      (cid: 2, video: video, audio: audio),
      (cid: 3, video: video, audio: audio),
    ]);
    expect(selection.cidSet, {1, 2, 3});
  });
}
