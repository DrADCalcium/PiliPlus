import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/hdr/diagnostics_sanitizer.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_report.dart';
import 'package:PiliPlus/utils/json_file_handler.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:catcher_2/utils/log_printer.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final logger = Logger(
  filter: ProductionFilter(),
  printer: PrettyLogPrinter(
    dateTimeFormat: PrettyLogPrinter.toEncodableFallback,
  ),
  level: kDebugMode ? .trace : .warning,
);

abstract final class LoggerUtils {
  static const _playbackKey = 'iosPlaybackFailures.v1';
  static const _playbackLimit = 8;
  static const _playbackEntryLimit = 4096;
  static WeakReference<PlaybackReportContext>? _latestPlaybackContext;

  static List<String> get playbackFailures {
    if (!Platform.isIOS || !Pref.enableLog) return const [];
    final raw = GStorage.localCache.get(_playbackKey);
    return raw is List
        ? raw.whereType<String>().map(DiagnosticsSanitizer.sanitize).toList()
        : const [];
  }

  static String playbackDiagnostic(
    PlaybackReportContext context, {
    String? terminal,
  }) {
    final attempts = context.failedAttempts;
    return DiagnosticsSanitizer.sanitize(
      [
        if (context.requestedQuality case final quality?) '请求档位 $quality',
        if (context.selectedQuality case final selected?) '实选档位 $selected',
        for (final attempt in attempts) attempt.exportText,
        for (final fallback in context.fallbackReasons)
          if (!attempts.any(
            (a) =>
                a.fallbackReason == fallback.reason &&
                a.detail == fallback.detail,
          ))
            '回退 ${fallback.exportText}',
        ?context.lastOutputEvidence,
        if (terminal != null) '最终失败 $terminal',
      ].join('\n'),
    );
  }

  // Handled playback failures never reach the uncaught exception logger.
  // Keep a bounded, local history independent of the live player.
  static Future<void> recordPlaybackFailure(
    PlaybackReportContext context, {
    String? terminal,
  }) async {
    try {
      if (!Platform.isIOS || !Pref.enableLog) return;
      final safe = playbackDiagnostic(context, terminal: terminal);
      final entries = playbackFailures;
      final grouped =
          entries.isNotEmpty &&
          identical(_latestPlaybackContext?.target, context);
      final timestamp = grouped
          ? entries.first.split('\n').first
          : DateTime.now().toIso8601String();
      final entry = '$timestamp\n$safe';
      // Keep the latest evidence and terminal reason if the report is truncated.
      final bounded = entry.length <= _playbackEntryLimit
          ? entry
          : '$timestamp\n…\n${entry.substring(entry.length - _playbackEntryLimit + timestamp.length + 3)}';
      final write = GStorage.localCache.put(_playbackKey, [
        bounded,
        ...entries.skip(grouped ? 1 : 0).take(_playbackLimit - 1),
      ]);
      _latestPlaybackContext = WeakReference(context);
      await write;
    } catch (_) {
      // Logging must never interrupt recovery.
    }
  }

  static File? _logFile;

  static Future<File> getLogsPath() async {
    if (_logFile != null) return _logFile!;

    String dir = (await getApplicationDocumentsDirectory()).path;
    final String filename = p.join(dir, '.pili_logs.json');
    final File file = File(filename);
    if (!file.existsSync()) {
      await file.create(recursive: true);
    }
    return _logFile = file;
  }

  static Future<bool> clearLogs() async {
    try {
      if (Platform.isIOS) {
        _latestPlaybackContext = null;
        await GStorage.localCache.deleteAll([
          _playbackKey,
          'iosLastEdrStage.v1',
        ]);
      }
      if (Pref.enableLog) {
        await JsonFileHandler.add(
          (raf) => raf.setPosition(0).then((raf) => raf.truncate(0)),
        );
      } else {
        final file = await getLogsPath();
        await file.writeAsBytes(const [], flush: true);
      }
    } catch (e) {
      // if (kDebugMode) debugPrint('Error clearing file: $e');
      return false;
    }
    return true;
  }
}
