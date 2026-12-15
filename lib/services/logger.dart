import 'dart:io';

import 'package:PiliPlus/plugin/pl_player/hdr/diagnostics_sanitizer.dart';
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
  static const _stageKey = 'iosLastEdrStage.v1';

  static String? get lastEdrStage => Platform.isIOS && Pref.enableLog
      ? GStorage.localCache.get(_stageKey) as String?
      : null;

  static Future<void> recordEdrStage(String stage) async {
    try {
      if (!Platform.isIOS || !Pref.enableLog) return;
      await GStorage.localCache.put(
        _stageKey,
        '${DateTime.now().toIso8601String()} ${DiagnosticsSanitizer.sanitize(stage)}',
      );
    } catch (_) {
      // Playback must remain independent of diagnostic storage.
    }
  }

  static List<String> get playbackFailures {
    if (!Platform.isIOS || !Pref.enableLog) return const [];
    final raw = GStorage.localCache.get(_playbackKey);
    return raw is List
        ? raw.whereType<String>().map(DiagnosticsSanitizer.sanitize).toList()
        : const [];
  }

  // Handled playback failures never reach the uncaught exception logger.
  // Keep a bounded, local history independent of the live player.
  static Future<void> recordPlaybackFailure(String text) async {
    try {
      if (!Platform.isIOS || !Pref.enableLog) return;
      final safe = DiagnosticsSanitizer.sanitize(text);
      final entries = [
        '${DateTime.now().toIso8601String()}\n$safe',
        ...playbackFailures,
      ];
      await GStorage.localCache.put(_playbackKey, entries.take(8).toList());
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
        await GStorage.localCache.deleteAll([_playbackKey, _stageKey]);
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
