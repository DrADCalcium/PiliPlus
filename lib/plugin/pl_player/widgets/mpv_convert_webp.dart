// ignore_for_file: implementation_imports

import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/backend_feature_bounds.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:get/get_rx/get_rx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/ffi/src/allocation.dart';
import 'package:media_kit/ffi/src/utf8.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as generated;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit/src/player/native/core/initializer.dart';

class MpvConvertWebp {
  final _mpv = NativePlayer.mpv;
  Pointer<generated.mpv_handle>? _ctx;
  final _completer = Completer<bool>();

  bool _success = false;
  bool _disposed = false;
  bool _terminalFailure = false;
  bool _sourceHdrDetected = false;
  bool _sourceColorConfirmed = false;
  bool _endedAtEof = false;
  DateTime? _lastColorCheckAt;
  String? _failureReason;

  final String url;
  final String outFile;
  final double start;
  final double duration;
  final RxDouble? progress;
  final WebpPreset preset;

  late final String _workingOutFile =
      '$outFile.part-${DateTime.now().microsecondsSinceEpoch}-${identityHashCode(this)}.webp';

  /// 当前播放后端的功能边界；为空时保持普通纹理 SDR 的旧行为。
  final BackendFeatureBounds? bounds;

  /// 待转码的片源是否属于 HDR 或杜比视界。
  final bool sourceHdr;

  MpvConvertWebp(
    this.url,
    this.outFile,
    this.start,
    double end, {
    this.progress,
    this.preset = WebpPreset.def,
    this.bounds,
    this.sourceHdr = false,
  }) : duration = end - start;

  /// 失败或被阻止时的中文原因，不包含地址、路径或令牌。
  String? get failureReason => _failureReason;

  /// 提前检查是否可以安全导出，供界面在弹出选项前阻止不支持的组合。
  static BackendFeatureSupport checkExport({
    required BackendFeatureBounds bounds,
    bool sourceHdr = false,
  }) => bounds.webpExport(sourceHdr: sourceHdr);

  Future<void> _init() async {
    final enableHA = Pref.enableHA;
    final ctx = await Initializer.create(
      _mpv,
      _onEvent,
      options: {
        'idle': 'once',
        'o': _workingOutFile,
        'start': start.toStringAsFixed(3),
        'end': (start + duration).toStringAsFixed(3),
        'of': 'webp',
        'ovc': 'libwebp_anim',
        'ofopts': 'loop=0',
        'ovcopts': 'preset=${preset.flag}',
        if (enableHA) 'vo': 'gpu',
        if (enableHA) 'hwdec': '${Pref.hardwareDecoding},auto-copy', // transcode only support copy
      },
    );
    if (_disposed) {
      Initializer.dispose(ctx);
      _mpv.mpv_terminate_destroy(ctx);
      _cleanupWorkingFile();
      return;
    }
    _ctx = ctx;
    _mpv.mpv_request_event(
      ctx,
      generated.mpv_event_id.MPV_EVENT_VIDEO_RECONFIG,
      1,
    );
    NativePlayer.setHeader(
      _mpv,
      ctx,
      userAgent: BrowserUa.pc,
      referer: HttpString.baseUrl,
    );
    _observeProperty('time-pos');
    final level = (kDebugMode ? 'info' : 'error').toNativeUtf8();
    _mpv.mpv_request_log_messages(ctx, level);
    calloc.free(level);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final ctx = _ctx;
    _ctx = null;
    if (ctx != null) {
      Initializer.dispose(ctx);
      _mpv.mpv_terminate_destroy(ctx);
    }
    _cleanupWorkingFile();
    if (!_completer.isCompleted) {
      _terminalFailure = true;
      _success = false;
      _failureReason ??= '已取消转码';
      _completer.complete(false);
    }
  }

  Future<bool> convert() async {
    final blocked = _checkExportSupport();
    if (blocked != null) {
      _failureReason = blocked;
      if (!_completer.isCompleted) _completer.complete(false);
      return false;
    }
    if (url.trim().isEmpty) {
      _failureReason = '缺少视频地址，无法导出';
      if (!_completer.isCompleted) _completer.complete(false);
      return false;
    }
    if (!start.isFinite ||
        start < 0 ||
        !duration.isFinite ||
        duration <= 0) {
      _failureReason = '导出时间段无效';
      if (!_completer.isCompleted) _completer.complete(false);
      return false;
    }
    try {
      await _init();
    } catch (_) {
      _markTerminalFailure('无法初始化转码解码器');
      if (!_completer.isCompleted) _completer.complete(false);
      dispose();
      return false;
    }
    if (_disposed || _ctx == null) {
      _failureReason ??= '已取消转码';
      if (!_completer.isCompleted) _completer.complete(false);
      return false;
    }
    if (!_command(['loadfile', url])) {
      _markTerminalFailure('无法加载视频源，已停止导出');
      if (!_completer.isCompleted) _completer.complete(false);
      dispose();
      return false;
    }
    return _completer.future;
  }

  void _markTerminalFailure(String reason) {
    if (_disposed) return;
    _terminalFailure = true;
    _success = false;
    _failureReason ??= reason;
  }

  void _failAndQuit(String reason) {
    if (_disposed || _terminalFailure) return;
    _markTerminalFailure(reason);
    if (!_command(['quit'])) {
      dispose();
    }
  }

  String? _checkExportSupport() {
    final effectiveBounds = bounds;
    if (effectiveBounds == null) {
      if (sourceHdr) {
        return '所选片源为 HDR/杜比视界，暂无经核实的 SDR 转码路径，已阻止导出以避免黑图或偏色';
      }
      return null;
    }
    final support = effectiveBounds.webpExport(sourceHdr: sourceHdr);
    return support.supported ? null : support.reason;
  }

  String? _readProperty(String name) {
    final ctx = _ctx;
    if (_disposed || ctx == null) return null;
    final key = name.toNativeUtf8();
    try {
      final value = _mpv.mpv_get_property_string(ctx, key);
      if (value == nullptr) return null;
      try {
        return value.toDartString();
      } finally {
        _mpv.mpv_free(value.cast());
      }
    } on Object {
      return null;
    } finally {
      calloc.free(key);
    }
  }

  /// 即使界面尚未传入片源信息，也在打开片源后检查实际色彩参数；
  /// 发现 HDR/杜比视界时立即停止，避免导出黑图或偏色图片。
  void _checkSourceHdrProperties({bool force = false}) {
    if (sourceHdr ||
        _sourceHdrDetected ||
        _disposed ||
        _terminalFailure) {
      return;
    }
    if (_sourceColorConfirmed && !force) return;
    final now = DateTime.now();
    final lastCheck = _lastColorCheckAt;
    if (!force &&
        lastCheck != null &&
        now.difference(lastCheck) < const Duration(milliseconds: 500)) {
      return;
    }
    _lastColorCheckAt = now;
    final gamma = _readProperty('video-params/gamma')?.trim().toLowerCase();
    final primaries = _readProperty(
      'video-params/primaries',
    )?.trim().toLowerCase();
    final matrix = _readProperty(
      'video-params/colormatrix',
    )?.trim().toLowerCase();
    final outGamma = _readProperty(
      'video-out-params/gamma',
    )?.trim().toLowerCase();
    final isHdr =
        gamma == 'pq' ||
        gamma == 'hlg' ||
        outGamma == 'pq' ||
        outGamma == 'hlg' ||
        primaries == 'bt.2020' ||
        matrix == 'dolbyvision';
    if (isHdr) {
      _sourceHdrDetected = true;
      _sourceColorConfirmed = true;
      _failAndQuit(
        '所选片源为 HDR/杜比视界，暂无经核实的 SDR 转码路径，已阻止导出以避免黑图或偏色',
      );
      return;
    }
    final hasColorInfo =
        (gamma != null && gamma.isNotEmpty) ||
        (primaries != null && primaries.isNotEmpty) ||
        (matrix != null && matrix.isNotEmpty) ||
        (outGamma != null && outGamma.isNotEmpty);
    if (hasColorInfo) {
      _sourceColorConfirmed = true;
    }
  }

  Future<void>? _onEvent(Pointer<generated.mpv_event> event) {
    if (_disposed) return null;
    switch (event.ref.event_id) {
      case generated.mpv_event_id.MPV_EVENT_PROPERTY_CHANGE:
        final prop = event.ref.data.cast<generated.mpv_event_property>().ref;
        if (prop.name == nullptr) break;
        if (prop.name.toDartString() == 'time-pos') {
          if (progress != null &&
              prop.format == generated.mpv_format.MPV_FORMAT_DOUBLE &&
              prop.data != nullptr) {
            progress!.value =
                (prop.data.cast<Double>().value - start) / duration;
          }
          _checkSourceHdrProperties();
        }
        break;
      case generated.mpv_event_id.MPV_EVENT_FILE_LOADED:
        if (!_terminalFailure) {
          _checkSourceHdrProperties(force: true);
          if (!_terminalFailure) {
            _success = true;
          }
        }
        break;
      case generated.mpv_event_id.MPV_EVENT_VIDEO_RECONFIG:
        _checkSourceHdrProperties(force: true);
        break;
      case generated.mpv_event_id.MPV_EVENT_END_FILE:
        final endFile = event.ref.data.cast<generated.mpv_event_end_file>().ref;
        if (endFile.reason ==
            generated.mpv_end_file_reason.MPV_END_FILE_REASON_EOF) {
          _endedAtEof = true;
        } else if (!_terminalFailure) {
          _failAndQuit(
            endFile.reason ==
                    generated.mpv_end_file_reason.MPV_END_FILE_REASON_ERROR
                ? '视频加载或转码失败，已停止导出'
                : '转码未正常结束，已停止导出',
          );
        }
        break;
      case generated.mpv_event_id.MPV_EVENT_LOG_MESSAGE:
        final log = event.ref.data.cast<generated.mpv_event_log_message>().ref;
        final level = log.level.toDartString().trim().toLowerCase();
        final category = switch (level) {
          'fatal' => '致命错误',
          'error' => '错误',
          'warn' => '警告',
          'warning' => '警告',
          'info' => '信息',
          'verbose' => '详细',
          'debug' => '调试',
          'trace' => '跟踪',
          _ => '其他',
        };
        debugPrint('WebpConvert: 日志类别 $category');
        if (level == 'fatal') {
          _failAndQuit('转码过程发生致命错误，已停止导出');
        } else if (level == 'error') {
          _failAndQuit('转码过程发生错误，已停止导出');
        }
        break;
      case generated.mpv_event_id.MPV_EVENT_SHUTDOWN:
        final loaded = _success;
        final normalEnd = _endedAtEof;
        final ok =
            loaded &&
            !_terminalFailure &&
            normalEnd &&
            _commitWorkingOutput();
        if (ok) {
          progress?.value = 1;
        } else {
          _terminalFailure = true;
          _success = false;
          _failureReason ??= !loaded
              ? '未能取得可用画面或转码失败'
              : !normalEnd
              ? '转码未正常结束，已停止导出'
              : '未能生成有效的输出文件，已停止导出';
          _cleanupWorkingFile();
        }
        if (!_completer.isCompleted) _completer.complete(ok);
        dispose();
        break;
    }
    return null;
  }

  /// 成功返回前确认临时输出文件存在、非空且带有 WebP 文件头。
  bool _validateWorkingOutput() {
    try {
      final file = File(_workingOutFile);
      if (!file.existsSync()) return false;
      if (file.lengthSync() < 20) return false;
      final raf = file.openSync(mode: FileMode.read);
      try {
        final header = raf.readSync(12);
        if (header.length < 12) return false;
        return header[0] == 0x52 &&
            header[1] == 0x49 &&
            header[2] == 0x46 &&
            header[3] == 0x46 &&
            header[8] == 0x57 &&
            header[9] == 0x45 &&
            header[10] == 0x42 &&
            header[11] == 0x50;
      } finally {
        raf.closeSync();
      }
    } on Object {
      return false;
    }
  }

  bool _commitWorkingOutput() {
    if (!_validateWorkingOutput()) return false;
    try {
      if (File(outFile).existsSync()) {
        _failureReason ??= '目标文件已存在，未覆盖已有文件';
        return false;
      }
      File(_workingOutFile).renameSync(outFile);
      return true;
    } on Object {
      return false;
    }
  }

  /// 只清理本次转码的临时输出，不触碰调用方指定的目标文件。
  void _cleanupWorkingFile() {
    try {
      final file = File(_workingOutFile);
      if (file.existsSync()) {
        file.deleteSync();
      }
    } on Object {
      // 清理失败时忽略，避免影响取消或失败结果返回。
    }
  }

  bool _command(List<String> args) {
    final ctx = _ctx;
    if (_disposed || ctx == null) return false;
    final pointers = args.map((e) => e.toNativeUtf8()).toList();
    final arr = calloc<Pointer<Uint8>>(pointers.length + 1);
    for (int i = 0; i < args.length; i++) {
      arr[i] = pointers[i];
    }

    final result = _mpv.mpv_command(ctx, arr);

    calloc.free(arr);
    pointers.forEach(calloc.free);
    return result >= 0;
  }

  void _observeProperty(String property) {
    final ctx = _ctx;
    if (_disposed || ctx == null) return;
    final name = property.toNativeUtf8();
    _mpv.mpv_observe_property(
      ctx,
      property.hashCode,
      name,
      generated.mpv_format.MPV_FORMAT_DOUBLE,
    );

    calloc.free(name);
  }
}

enum WebpPreset {
  none('none', '无', '不使用预设'),
  def('default', '默认', '默认预设'),
  picture('picture', '图片', '数码照片，如人像、室内拍摄'),
  photo('photo', '照片', '户外摄影，自然光环境'),
  drawing('drawing', '绘图', '手绘或线稿，高对比度细节'),
  icon('icon', '图标', '小型彩色图像'),
  text('text', '文本', '文字类'),
  ;

  final String flag;
  final String name;
  final String desc;

  const WebpPreset(this.flag, this.name, this.desc);
}
