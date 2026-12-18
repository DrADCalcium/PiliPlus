import 'package:PiliPlus/plugin/pl_player/hdr/windows_selection.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:path/path.dart' as path;

sealed class DataSource {
  final String videoSource;
  final String? audioSource;

  final WindowsSelection? selection;
  final void Function(String reason)? onHdrFailure;

  DataSource({
    this.selection,
    this.onHdrFailure,
    required this.videoSource,
    required this.audioSource,
  });
}

class NetworkSource extends DataSource {
  NetworkSource({
    super.selection,
    super.onHdrFailure,
    required super.videoSource,
    required super.audioSource,
  });
}

class FileSource extends DataSource {
  final String dir;
  final bool isMp4;

  static String videoPath(String dir, String typeTag, bool isMp4) => path.join(
    dir,
    typeTag,
    isMp4 ? PathUtils.videoNameType1 : PathUtils.videoNameType2,
  );

  FileSource({
    super.selection,
    super.onHdrFailure,
    required this.dir,
    required this.isMp4,
    required bool hasDashAudio,
    required String typeTag,
  }) : super(
         videoSource: videoPath(dir, typeTag, isMp4),
         audioSource: isMp4 || !hasDashAudio
             ? null
             : path.join(dir, typeTag, PathUtils.audioNameType2),
       );
}
