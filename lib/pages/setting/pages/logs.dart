import 'dart:async' show Timer;
import 'dart:convert' show jsonDecode, utf8;
import 'dart:io' show Platform;

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/common/widgets/button/icon_button.dart';
import 'package:PiliPlus/common/widgets/loading_widget/loading_widget.dart';
import 'package:PiliPlus/common/widgets/selection_text.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/diagnostics_sanitizer.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/ios_display.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/storage_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:catcher_2/catcher_2.dart';
import 'package:catcher_2/utils/log_printer.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

const _snackBarDisplayDuration = Duration(seconds: 1);

// 仅导出这些固定的安全字段，避免把设备标识、主机名或账号信息带出。
const _safeDeviceKeys = <String>[
  'model',
  'manufacturer',
  'systemName',
  'versionRelease',
  'versionSdk',
  'productName',
  'displayVersion',
  'buildNumber',
  'arch',
  'activeCPUs',
  'supportedAbis',
];
const _safeApplicationKeys = <String>[
  'appName',
  'version',
  'buildNumber',
  'packageName',
];
const _safeCustomKeys = <String>['Commit Hash', 'Build Time', 'MPV Api Version'];

List<String> _whitelistedEntries(Map<String, dynamic> map, List<String> keys) {
  final lines = <String>[];
  for (final key in keys) {
    final value = map[key];
    if (value == null) continue;
    final text = DiagnosticsSanitizer.sanitize(value.toString().trim());
    if (text.isEmpty) continue;
    lines.add('$key: $text');
  }
  return lines;
}

Map<String, dynamic> _whitelistedMap(
  Map<String, dynamic> map,
  List<String> keys,
) => <String, dynamic>{
  for (final key in keys)
    if (map[key] != null) key: map[key],
};

String _buildSanitizedInfoText(_DeviceInfo? info) {
  final buffer = StringBuffer()
    ..writeln('PiliPlus 设备与构建信息')
    ..writeln(
      '系统: ${DiagnosticsSanitizer.sanitize(Platform.operatingSystemVersion)}',
    );
  if (info != null) {
    final device = _whitelistedEntries(info.$1, _safeDeviceKeys);
    final application = _whitelistedEntries(info.$2, _safeApplicationKeys);
    final custom = _whitelistedEntries(info.$3, _safeCustomKeys);
    if (device.isNotEmpty) {
      buffer.writeln('设备信息:');
      for (final line in device) {
        buffer.writeln(line);
      }
    }
    if (application.isNotEmpty) {
      buffer.writeln('应用信息:');
      for (final line in application) {
        buffer.writeln(line);
      }
    }
    if (custom.isNotEmpty) {
      buffer.writeln('编译信息:');
      for (final line in custom) {
        buffer.writeln(line);
      }
    }
  }
  return DiagnosticsSanitizer.sanitize(buffer.toString().trimRight());
}

String _buildSanitizedReportText(Report report) {
  final buffer = StringBuffer()
    ..writeln(
      '时间: ${DiagnosticsSanitizer.sanitize(report.dateTime.toIso8601String())}',
    )
    ..writeln(
      '错误: ${DiagnosticsSanitizer.sanitize(report.error.toString().trim())}',
    );
  final stack = report.stackTrace?.toString();
  if (stack != null && stack.trim().isNotEmpty && stack.trim() != 'null') {
    buffer
      ..writeln('堆栈:')
      ..writeln(DiagnosticsSanitizer.sanitize(stack));
  }
  return DiagnosticsSanitizer.sanitize(buffer.toString().trimRight());
}

class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  List<_ExpandedItem<Report>> logsContent = [];
  _ExpandedItem<_DeviceInfo>? _deviceInfo;
  late bool enableLog = Pref.enableLog;

  @override
  void initState() {
    _initDeviceInfo();
    getLog();
    super.initState();
  }

  void _initDeviceInfo() {
    if (Catcher2.instance case final c?) {
      _deviceInfo = _ExpandedItem((
        c.deviceParameters,
        c.applicationParameters,
        c.customParameters,
      ));
    }
  }

  Future<void> getLog() async {
    final logsPath = await LoggerUtils.getLogsPath();
    logsContent = (await logsPath.readAsLines()).reversed.map((i) {
      try {
        final log = Report.fromJson(jsonDecode(i));
        return _ExpandedItem(log);
      } catch (_) {
        return _ExpandedItem(
          Report(
            '此条日志格式异常，已跳过原始内容',
            null,
            DateTime.now(),
            const {},
            const {},
            const {},
            null,
          ),
        );
      }
    }).toList();
    if (mounted) {
      setState(() {});
    }
  }

  Future<String> _buildDiagnosticLogText() async {
    final now = DateTime.now();
    final info = _deviceInfo?.item;
    final buffer = StringBuffer()
      ..writeln('PiliPlus 脱敏诊断日志')
      ..writeln('时间: ${now.toIso8601String()}')
      ..writeln(
        '系统: ${DiagnosticsSanitizer.sanitize(Platform.operatingSystemVersion)}',
      );
    if (info != null) {
      for (final line in _whitelistedEntries(info.$2, _safeApplicationKeys)) {
        buffer.writeln(line);
      }
      for (final line in _whitelistedEntries(info.$1, _safeDeviceKeys)) {
        buffer.writeln('设备 $line');
      }
      for (final line in _whitelistedEntries(info.$3, _safeCustomKeys)) {
        buffer.writeln(line);
      }
    }
    if (Platform.isIOS) {
      if (LoggerUtils.lastEdrStage case final stage?) {
        buffer.writeln('最近一次 EDR 播放阶段 $stage');
      }
      final failures = LoggerUtils.playbackFailures;
      buffer.writeln('播放故障记录共 ${failures.length} 条（最新在前）');
      for (final failure in failures) {
        buffer.writeln(failure);
      }
      try {
        buffer.writeln(
          DiagnosticsSanitizer.sanitize(await IosDisplayMonitor.exportReport()),
        );
      } catch (_) {
        buffer.writeln('屏幕能力暂不可用');
      }
    }
    final entries = List<_ExpandedItem<Report>>.of(logsContent);
    buffer.writeln('错误记录共 ${entries.length} 条');
    for (final entry in entries) {
      buffer
        ..writeln()
        ..writeln(_buildSanitizedReportText(entry.item));
    }
    return DiagnosticsSanitizer.sanitize(buffer.toString().trimRight());
  }

  Future<void> copyLogs() async {
    final text = await _buildDiagnosticLogText();
    await Utils.copyText(
      '```\n$text```',
      needToast: false,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已复制脱敏诊断日志'),
          duration: _snackBarDisplayDuration,
        ),
      );
    }
  }

  Future<void> exportLogs() async {
    final now = DateTime.now();
    final text = await _buildDiagnosticLogText();
    await StorageUtils.saveBytes2File(
      name: 'PiliPlus_error_logs_${DateFormatUtils.only0_9.format(now)}.txt',
      bytes: utf8.encode(DiagnosticsSanitizer.sanitize(text)),
    );
  }

  Future<void> clearLogs() async {
    if (await LoggerUtils.clearLogs()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('已清空'),
            duration: _snackBarDisplayDuration,
          ),
        );
        logsContent.clear();
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.viewPaddingOf(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('日志'),
        actions: [
          PopupMenuButton(
            itemBuilder: (_) => [
              if (kDebugMode)
                PopupMenuItem(
                  onTap: () => Timer.periodic(
                    const Duration(milliseconds: 3500),
                    (timer) {
                      Utils.reportError('Manual', StackTrace.current);
                      if (timer.tick > 3) {
                        timer.cancel();
                        if (mounted) getLog();
                      }
                    },
                  ),
                  child: const Text('引发错误'),
                ),
              PopupMenuItem(
                onTap: () {
                  enableLog = !enableLog;
                  GStorage.setting.put(SettingBoxKey.enableLog, enableLog);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('已${enableLog ? '开启' : '关闭'}，重启生效'),
                      duration: _snackBarDisplayDuration,
                    ),
                  );
                },
                child: Text('${enableLog ? '关闭' : '开启'}日志'),
              ),
              PopupMenuItem(
                onTap: copyLogs,
                child: const Text('复制日志（已脱敏）'),
              ),
              PopupMenuItem(
                onTap: exportLogs,
                child: const Text('导出错误日志到文件（已脱敏）'),
              ),
              PopupMenuItem(
                onTap: () =>
                    PageUtils.launchURL('${Constants.sourceCodeUrl}/issues'),
                child: const Text('错误反馈'),
              ),
              PopupMenuItem(
                onTap: clearLogs,
                child: const Text('清空日志'),
              ),
            ],
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: logsContent.isNotEmpty ||
              _deviceInfo != null ||
              LoggerUtils.playbackFailures.isNotEmpty
          ? Padding(
              padding: EdgeInsets.only(
                left: padding.left + 12,
                right: padding.right + 12,
              ),
              child: CustomScrollView(
                slivers: [
                  if (LoggerUtils.playbackFailures.isNotEmpty)
                    SliverToBoxAdapter(
                      child: ExpansionTile(
                        title: const Text('最近的播放故障'),
                        children: [
                          for (final entry in LoggerUtils.playbackFailures)
                            ListTile(
                              title: Text(entry),
                              onTap: () => Utils.copyText(entry),
                            ),
                        ],
                      ),
                    ),
                  if (_deviceInfo != null)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const .only(bottom: 12),
                        child: _InfoCard(info: _deviceInfo!),
                      ),
                    ),
                  SliverPadding(
                    padding: EdgeInsets.only(bottom: padding.bottom + 100),
                    sliver: SliverList.separated(
                      itemCount: logsContent.length,
                      itemBuilder: (context, index) =>
                          _ReportCard(report: logsContent[index]),
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                    ),
                  ),
                ],
              ),
            )
          : scrollableError,
    );
  }
}

typedef _DeviceInfo = (
  Map<String, dynamic>,
  Map<String, dynamic>,
  Map<String, dynamic>,
);

class _InfoCard extends StatelessWidget {
  final _ExpandedItem<_DeviceInfo> info;

  const _InfoCard({required this.info});

  Widget _buildMapSection(
    Color color,
    String title,
    Map<String, dynamic> map,
  ) {
    if (map.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      spacing: 4,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text(
          title,
          style: TextStyle(fontWeight: .bold, color: color, fontSize: 15),
        ),
        ...map.entries.map(
          (entry) => Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '• ${entry.key}: ',
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                TextSpan(
                  text: DiagnosticsSanitizer.sanitize(
                    entry.value.toString(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return _card([
      Row(
        children: [
          Icon(
            Icons.info_outline,
            size: 22,
            color: colorScheme.primary,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '相关信息',
              style: TextStyle(fontWeight: .bold, fontSize: 15),
              maxLines: 1,
              overflow: .ellipsis,
            ),
          ),
          iconButton(
            size: 34,
            iconSize: 22,
            tooltip: '复制',
            onPressed: () {
              final report = _buildSanitizedInfoText(info.item);
              Utils.copyText('```\n$report```', needToast: false);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('已将脱敏后的相关信息复制至剪贴板'),
                  duration: _snackBarDisplayDuration,
                ),
              );
            },
            icon: const Icon(Icons.copy_outlined, size: 16),
          ),
          iconButton(
            size: 34,
            iconSize: 22,
            tooltip: info.isExpanded ? '收起' : '展开',
            icon: Icon(
              info.isExpanded ? Icons.expand_less : Icons.expand_more,
            ),
            onPressed: () {
              info.isExpanded = !info.isExpanded;
              (context as Element).markNeedsBuild();
            },
          ),
        ],
      ),
      if (info.isExpanded) ...[
        _buildMapSection(
          colorScheme.primary,
          '设备信息',
          _whitelistedMap(info.item.$1, _safeDeviceKeys),
        ),
        _buildMapSection(
          colorScheme.primary,
          '应用信息',
          _whitelistedMap(info.item.$2, _safeApplicationKeys),
        ),
        _buildMapSection(
          colorScheme.primary,
          '编译信息',
          _whitelistedMap(info.item.$3, _safeCustomKeys),
        ),
      ],
    ]);
  }
}

class _ReportCard extends StatelessWidget {
  final _ExpandedItem<Report> report;

  const _ReportCard({required this.report});

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final safeError = DiagnosticsSanitizer.sanitize(
      report.item.error.toString().trim(),
    );
    final rawStack = report.item.stackTrace?.toString();
    final safeStack = rawStack == null
        ? null
        : DiagnosticsSanitizer.sanitize(rawStack);
    late final stackTrace = PrettyLogPrinter.formatStackString(
      safeStack,
      -1,
    );
    final dateTime = DateFormatUtils.longFormatDs.format(report.item.dateTime);
    return _card([
      Row(
        crossAxisAlignment: .start,
        children: [
          Expanded(
            child: Column(
              spacing: 6,
              crossAxisAlignment: .start,
              children: [
                Text(
                  safeError,
                  style: const TextStyle(fontWeight: .bold, fontSize: 15),
                  maxLines: 2,
                  overflow: .ellipsis,
                ),
                Text(
                  dateTime,
                  style: TextStyle(
                    height: 1.2,
                    color: colorScheme.outline,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          iconButton(
            size: 34,
            iconSize: 22,
            tooltip: '复制',
            onPressed: () {
              final text = _buildSanitizedReportText(report.item);
              Utils.copyText('```\n$text```', needToast: false);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('已将 $dateTime 的脱敏日志复制至剪贴板'),
                  duration: _snackBarDisplayDuration,
                ),
              );
            },
            icon: const Icon(Icons.copy_outlined, size: 16),
          ),
          iconButton(
            size: 34,
            iconSize: 22,
            tooltip: report.isExpanded ? '收起' : '展开',
            icon: Icon(
              report.isExpanded ? Icons.expand_less : Icons.expand_more,
            ),
            onPressed: () {
              report.isExpanded = !report.isExpanded;
              (context as Element).markNeedsBuild();
            },
          ),
        ],
      ),
      if (report.isExpanded) ...[
        const SizedBox(height: 16),
        Text(
          '错误详情',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: colorScheme.error,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const .all(12),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: const .all(.circular(8)),
            border: .all(color: colorScheme.outline.withValues(alpha: 0.5)),
          ),
          child: SelectionText(
            safeError,
            style: TextStyle(
              fontFamily: 'Monospace',
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        // stackTrace may be null or String("null") or blank
        if (stackTrace != null && stackTrace.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            '堆栈跟踪',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: colorScheme.error,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const .all(12),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: const .all(.circular(8)),
              border: .all(color: colorScheme.outline.withValues(alpha: 0.5)),
            ),
            child: SelectionText.rich(
              TextSpan(
                children: stackTrace
                    .map(
                      (i) => TextSpan(
                        text: '$i\n',
                        style: i.contains('(package:${Constants.appName}')
                            ? TextStyle(
                                color: colorScheme.onSurface,
                                fontWeight: .w600,
                              )
                            : TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                    .toList(),
              ),
              style: const TextStyle(fontFamily: 'Monospace', fontSize: 13),
            ),
          ),
        ],
      ],
    ]);
  }
}

Widget _card(List<Widget> contents) {
  return Card(
    child: Padding(
      padding: const .all(12),
      child: Column(
        crossAxisAlignment: .stretch,
        children: contents,
      ),
    ),
  );
}

class _ExpandedItem<T> {
  bool isExpanded = false;
  final T item;

  _ExpandedItem(this.item);

  @override
  String toString() => item.toString();
}
