import 'package:PiliPlus/plugin/pl_player/hdr/recovery_ledger.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/track_selection.dart';
import 'package:PiliPlus/plugin/pl_player/models/dash_source.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:path/path.dart' as path;

sealed class DataSource {
  final String videoSource;
  final String? audioSource;

  final TrackSelection? selection;

  /// 旧平台路径的 HDR 输出失败回调；iOS 正常在线点播使用
  /// [onRecoveryFailure] 交给恢复账本统一处理。
  final void Function(String reason)? onHdrFailure;

  /// iOS 正常在线点播的分类失败回调。旧平台与验证模式不设置此回调。
  final void Function(String reason, RecoveryFailure failure)? onRecoveryFailure;

  /// 页面允许尝试系统播放的点播或双轨缓存。控制器仍须重新检查
  /// 实际格式、显示能力和验证矩阵。
  final bool allowSystemRoute;

  DataSource({
    this.selection,
    this.onHdrFailure,
    this.onRecoveryFailure,
    this.allowSystemRoute = false,
    required this.videoSource,
    required this.audioSource,
  });
}

class NetworkSource extends DataSource {
  final DashSource? dash;

  NetworkSource({
    super.selection,
    super.onHdrFailure,
    super.onRecoveryFailure,
    super.allowSystemRoute,
    required super.videoSource,
    required super.audioSource,
    this.dash,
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
    super.allowSystemRoute,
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
