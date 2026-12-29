import 'package:PiliPlus/plugin/pl_player/hdr/backend_feature_bounds.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/diagnostics_sanitizer.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/playback_report.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/recovery_ledger.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:flutter_test/flutter_test.dart';

PlaybackReport _sample({
  PlaybackBackend backend = PlaybackBackend.avPlayerFormal,
  bool verification = false,
}) => PlaybackReport(
  sessionId: 3,
  attemptNumber: 3,
  backend: backend,
  outputKind: VideoOutputKind.avPlayerLayer,
  outputStage: OutputStage.firstFrame,
  verification: verification,
  requestedQuality: 126,
  actualQuality: 125,
  actualCodec: 'hev1.1.6.L120.90',
  sourceFormat: 'HEVC',
  container: 'HLS fMP4 本地清单',
  sourceEvidence: '轨道元数据/初始化段',
  dolbyVision: true,
  dolbyProfileLabel: '8.1',
  dolbyLevel: 7,
  dolbyCompatibility: 'HDR10 兼容',
  dolbyBaseLayer: 'HDR10 基础层',
  dvConfigSummary: 'RPU 是 · BL 是 · EL 否（仅配置声明，不是实际应用证据）',
  transferLabel: 'PQ（16）',
  sourceBitDepth: 10,
  colorProcessing: '杜比视界 8.1 · HDR10 兼容层',
  dynamicMetadataStatus: '未应用动态元数据（播放兼容基础层）',
  confirmedOutput: ConfirmedOutput.pqBt2020,
  outputConfirmed: true,
  hdrConfirmed: true,
  sourceColor: 'bt.2020 / pq / p010le / 10 bit',
  filterColor: 'bt.2020 / pq / p010le / 10 bit',
  targetColor: 'bt.2020 / pq',
  decoder: 'videotoolbox',
  layerSummary: 'AVPlayerLayer 条目就绪 是 · 图层可显示 是（实际色彩未确认）',
  framePresented: true,
  reshapingVerified: false,
  displaySummary: 'iOS 内置屏 · 前台 是 · AVPlayer HDR 资格 是',
  displayHeadroom: 'EDR 当前 1.20 / 潜在 2.00',
  failureSummary: '完整地址 https://example.bilivideo.com/a.m3u8?token=leak',
  finalCandidateLabel: '独立 HDR 真彩 125',
  openDurationMs: 1250,
  failedAttempts: const [
    PlaybackFailedAttempt(
      attemptNumber: 1,
      failure: RecoveryFailure.output,
      fallbackReason: PlaybackFallbackReason.profileUnsupported,
      stage: PlaybackAttemptStage.startup,
      addressPhase: RecoveryAddressPhase.initial,
      backend: PlaybackBackend.avPlayerFormal,
      outputKind: VideoOutputKind.avPlayerLayer,
      candidateLabel: '系统原生候选（未确认原生杜比视界）',
      detail:
          '系统候选未就绪，地址 https://example.bilivideo.com/b.m3u8?token=leak，'
          '路径 C:\\Users\\Alice\\sample.mov',
    ),
    PlaybackFailedAttempt(
      attemptNumber: 2,
      failure: RecoveryFailure.display,
      fallbackReason: PlaybackFallbackReason.displayChanged,
      stage: PlaybackAttemptStage.runtime,
      addressPhase: RecoveryAddressPhase.backup,
      backend: PlaybackBackend.iosMpvEdr,
      outputKind: VideoOutputKind.iosEdr,
      candidateLabel: '杜比视界 8.1 动态映射',
      detail: '当前屏幕的渲染目标未确认',
    ),
  ],
  fallbackReasons: const [
    PlaybackReportReason(
      PlaybackFallbackReason.profileUnsupported,
      detail: '当前设备不支持该 DV Profile，路径 C:\\Users\\Alice\\sample.mov',
    ),
    PlaybackReportReason(
      PlaybackFallbackReason.displayChanged,
      detail: '当前屏幕的渲染目标未确认',
    ),
    PlaybackReportReason(
      PlaybackFallbackReason.userForcedSdr,
      detail: '视频动态范围策略为强制 SDR',
    ),
  ],
  unconfirmedItems: const ['系统播放实际动态范围与原生杜比视界生效'],
  pipSummary: 'iOS 画中画 未激活 · 受控验证不支持画中画',
  pipActive: false,
  pipHolding: false,
  restrictedCapabilities: const ['受控验证不支持画中画', '截图：系统播放器不提供原视频取帧接口'],
  capabilitySummary: const ['画面比例 拉伸/自动/裁剪', '截图 不可用'],
  evidenceSources: const ['AVPlayerItem/图层就绪状态（不提供输出色彩证明）'],
  decisionLines: const [
    '请求 126 → 实际 125',
    'Cookie: SESSDATA=leakvalue; bili_jct=leak2',
  ],
  notes: const ['受控验证结果不代表已验证，不写入正式能力'],
);

void main() {
  group('PlaybackReport', () {
    test('显示与导出文本包含轨道、格式、后端、输出、耗时、候选与失败轨迹', () {
      final report = _sample();
      final display = report.toDisplayText();
      final exported = report.toExportText();

      expect(display, contains('会话 3 · 尝试 3'));
      expect(display, contains('请求 126（杜比视界）'));
      expect(display, contains('实际 125（HDR 真彩）'));
      expect(display, contains('HEVC'));
      expect(display, contains('Profile 8.1'));
      expect(display, contains('HDR10 兼容'));
      expect(display, contains('AVPlayer 正式系统播放（DV 处理未确认）'));
      expect(display, contains('最终候选 独立 HDR 真彩 125'));
      expect(
        display,
        contains('打开耗时 1250 ms（单调时钟，已冻结，不含播放时长）'),
      );
      expect(display, contains('颜色处理 杜比视界 8.1 · HDR10 兼容层'));
      expect(display, contains('动态元数据 未应用动态元数据（播放兼容基础层）'));
      expect(display, contains('已确认输出 PQ / BT.2020'));
      expect(display, contains('EDR 当前 1.20 / 潜在 2.00'));
      expect(display, contains('失败尝试'));
      expect(display, contains('尝试 1'));
      expect(display, contains('启动期（startup）'));
      expect(display, contains('初始地址'));
      expect(display, contains('尝试 2'));
      expect(display, contains('运行期（runtime）'));
      expect(display, contains('备用地址'));
      expect(display, contains('AVPlayerLayer'));
      expect(display, contains('系统播放器'));
      expect(display, contains('profileUnsupported'));
      expect(display, contains('displayChanged'));
      expect(display, contains('userForcedSdr'));
      expect(display, contains('受控验证不支持画中画'));

      expect(exported, contains('编码 hev1.1.6.L120.90'));
      expect(exported, contains('DV 配置 RPU 是 · BL 是 · EL 否'));
      expect(exported, contains('源色彩 bt.2020 / pq / p010le / 10 bit'));
      expect(exported, contains('解码器 videotoolbox'));
      expect(exported, contains('证据来源 AVPlayerItem/图层就绪状态'));
      expect(exported, contains('单次打开耗时 1250 ms'));
      expect(exported, contains('最终候选 独立 HDR 真彩 125'));
      expect(exported, contains('失败尝试'));
      expect(exported, contains('失败类型 display'));
      expect(exported, contains('回退分类 displayChanged'));
      expect(exported, contains('地址 backup（备用地址）'));
      expect(exported, contains('决策记录'));
      expect(exported, contains('不等于原生杜比视界生效'));
    });

    test('区分普通纹理、Windows 输出、EDR、正式系统与受控验证', () {
      const texture = PlaybackReport(
        sessionId: 1,
        attemptNumber: 1,
        backend: PlaybackBackend.texture,
      );
      const windows = PlaybackReport(
        sessionId: 1,
        attemptNumber: 1,
        backend: PlaybackBackend.windowsNative,
      );
      const edr = PlaybackReport(
        sessionId: 1,
        attemptNumber: 1,
        backend: PlaybackBackend.iosMpvEdr,
      );
      const formal = PlaybackReport(
        sessionId: 1,
        attemptNumber: 1,
        backend: PlaybackBackend.avPlayerFormal,
      );
      const verification = PlaybackReport(
        sessionId: 1,
        attemptNumber: 1,
        backend: PlaybackBackend.avPlayerVerification,
      );

      expect(texture.backendLabel, contains('mpv 普通纹理输出'));
      expect(windows.backendLabel, contains('Windows 原生 D3D11 输出'));
      expect(edr.backendLabel, contains('iOS mpv EDR'));
      expect(formal.backendLabel, contains('正式系统播放'));
      expect(verification.backendLabel, contains('受控验证'));
      for (final label in [
        texture.backendLabel,
        windows.backendLabel,
        edr.backendLabel,
        formal.backendLabel,
        verification.backendLabel,
      ]) {
        expect(label, isNot(contains('原生杜比视界')));
      }
    });

    test('两个文本入口都移除地址、查询参数、凭据、Cookie 与本地路径', () {
      final report = _sample(
        backend: PlaybackBackend.avPlayerVerification,
        verification: true,
      );
      for (final text in [
        report.toDisplayText(),
        report.toExportText(),
      ]) {
        expect(text, isNot(contains('https')));
        expect(text, isNot(contains('bilivideo.com')));
        expect(text, isNot(contains('token=leak')));
        expect(text, isNot(contains('SESSDATA')));
        expect(text, isNot(contains('leakvalue')));
        expect(text, isNot(contains('leak2')));
        expect(text, isNot(contains(r'C:\Users')));
        expect(text, isNot(contains('Alice')));
        expect(text, contains('受控验证'));
      }
    });

    test('回退原因区分输入校验与解码失败且都可安全输出', () {
      expect(
        PlaybackFallbackReason.values.map((e) => e.code).toSet(),
        {
          'sourceUnavailable',
          'invalidContainer',
          'profileUnsupported',
          'surfaceRejected',
          'outputTimeout',
          'displayChanged',
          'userForcedSdr',
        },
      );
      final report = PlaybackReport(
        sessionId: 9,
        attemptNumber: 1,
        fallbackReasons: [
          for (final reason in PlaybackFallbackReason.values)
            PlaybackReportReason(reason, detail: '证据 ${reason.code}'),
        ],
      );
      final exported = report.toExportText();
      for (final reason in PlaybackFallbackReason.values) {
        expect(exported, contains(reason.code));
        expect(exported, contains(reason.label));
      }
    });

    test('失败尝试记录覆盖超时、续期、备用与真实类型', () {
      const report = PlaybackReport(
        sessionId: 4,
        attemptNumber: 3,
        requestedQuality: 126,
        actualQuality: 125,
        finalCandidateLabel: 'SDR 备用轨道',
        openDurationMs: 420,
        failedAttempts: [
          PlaybackFailedAttempt(
            attemptNumber: 1,
            failure: RecoveryFailure.network,
            fallbackReason: PlaybackFallbackReason.sourceUnavailable,
            stage: PlaybackAttemptStage.runtime,
            addressPhase: RecoveryAddressPhase.backup,
            backend: PlaybackBackend.texture,
            outputKind: VideoOutputKind.texture,
            candidateLabel: 'SDR 纹理输出',
            detail: '视频链接或网络请求失败',
          ),
          PlaybackFailedAttempt(
            attemptNumber: 2,
            failure: RecoveryFailure.output,
            fallbackReason: PlaybackFallbackReason.outputTimeout,
            stage: PlaybackAttemptStage.timeout,
            backend: PlaybackBackend.avPlayerFormal,
            outputKind: VideoOutputKind.avPlayerLayer,
            candidateLabel: '系统原生候选',
            detail: '播放器初始化超时',
          ),
          PlaybackFailedAttempt(
            attemptNumber: 3,
            failure: RecoveryFailure.renewal,
            fallbackReason: PlaybackFallbackReason.sourceUnavailable,
            stage: PlaybackAttemptStage.renewal,
            addressPhase: RecoveryAddressPhase.renewed,
            backend: PlaybackBackend.iosMpvEdr,
            outputKind: VideoOutputKind.iosEdr,
            candidateLabel: '杜比视界 8.1 动态映射',
            detail: '播放地址续期失败',
          ),
        ],
      );
      final display = report.toDisplayText();
      final exported = report.toExportText();

      expect(display, contains('请求 126（杜比视界） → 实际 125（HDR 真彩）'));
      expect(display, contains('类型 network/sourceUnavailable'));
      expect(display, contains('类型 output/outputTimeout'));
      expect(display, contains('类型 renewal/sourceUnavailable'));
      expect(display, contains('超时（timeout）'));
      expect(display, contains('地址续期（renewal）'));
      expect(display, contains('备用地址'));
      expect(display, contains('续期地址'));
      expect(display, contains('播放器初始化超时'));
      expect(display, contains('SDR 备用轨道'));
      expect(display, contains('打开耗时 420 ms'));

      expect(exported, contains('失败类型 network'));
      expect(exported, contains('失败类型 output'));
      expect(exported, contains('失败类型 renewal'));
      expect(exported, contains('回退分类 outputTimeout'));
      expect(exported, contains('回退分类 sourceUnavailable'));
      expect(exported, contains('阶段 timeout（超时）'));
      expect(exported, contains('阶段 renewal（地址续期）'));
      expect(exported, contains('地址 renewed（续期地址）'));
      expect(exported, contains('原因 播放地址续期失败'));
    });

    test('缺少数据时保持未确认，不臆造输出或原生杜比视界结论', () {
      const report = PlaybackReport(sessionId: 0, attemptNumber: 1);
      final display = report.toDisplayText();
      final exported = report.toExportText();

      expect(display, contains('已确认输出 未确认'));
      expect(display, contains('轨道 请求 未确认 → 实际 未确认'));
      expect(display, contains('显示 未确认'));
      expect(display, contains('最终候选 未确认'));
      expect(display, contains('打开耗时 未确认'));
      expect(exported, contains('单次打开耗时 未确认'));
      expect(exported, contains('已确认输出 未确认'));
      expect(exported, contains('失败尝试 无'));
      expect(exported, isNot(contains('原生杜比视界已生效')));
      expect(exported, contains('不等于原生杜比视界生效'));
    });
  });

  group('PlaybackReportContext', () {
    test('输入被拒绝时分开导出请求和实选档位、轨道及校验阶段', () {
      final context = PlaybackReportContext(
        sessionId: 7,
        requestedQuality: 125,
        selectedQuality: 116,
      );
      final number = context.beginAttempt(
        backend: PlaybackBackend.avPlayerFormal,
        outputKind: VideoOutputKind.avPlayerLayer,
      );
      context.recordFailure(
        PlaybackFailedAttempt(
          attemptNumber: number,
          failure: RecoveryFailure.container,
          fallbackReason: PlaybackFallbackReason.invalidContainer,
          stage: PlaybackAttemptStage.startup,
          detail: '视频轨 116 HEVC · 音轨 30280 · 视频轨 · 首段 · 编辑列表与首段重排偏移不匹配',
        ),
      );
      final text = LoggerUtils.playbackDiagnostic(context);
      expect(text, contains('请求档位 125'));
      expect(text, contains('实选档位 116'));
      expect(text, contains('音轨 30280'));
      expect(text, contains('首段'));
      expect(text, contains('invalidContainer'));
      expect(text, isNot(contains('profileUnsupported')));
    });

    test('同一上下文延续尝试编号、限制历史并忽略旧尝试回调', () {
      final context = PlaybackReportContext(
        sessionId: 7,
        requestedQuality: 126,
      );
      final first = context.beginAttempt(
        backend: PlaybackBackend.avPlayerFormal,
        outputKind: VideoOutputKind.avPlayerLayer,
        candidateLabel: '系统原生候选',
      );
      expect(first, 1);
      context.recordFailure(
        PlaybackFailedAttempt(
          attemptNumber: first,
          failure: RecoveryFailure.output,
          fallbackReason: PlaybackFallbackReason.surfaceRejected,
          stage: PlaybackAttemptStage.startup,
          backend: PlaybackBackend.avPlayerFormal,
          outputKind: VideoOutputKind.avPlayerLayer,
          candidateLabel: '系统原生候选',
          detail: '系统播放器初始化失败',
        ),
      );
      final second = context.beginAttempt(
        backend: PlaybackBackend.iosMpvEdr,
        outputKind: VideoOutputKind.iosEdr,
        candidateLabel: '杜比视界 8.1 动态映射',
        addressPhase: RecoveryAddressPhase.backup,
      );
      expect(second, 2);
      context.recordFailure(
        PlaybackFailedAttempt(
          attemptNumber: first,
          failure: RecoveryFailure.network,
          fallbackReason: PlaybackFallbackReason.sourceUnavailable,
          stage: PlaybackAttemptStage.runtime,
          detail: '迟到旧回调',
        ),
      );
      expect(context.failedAttempts.length, 1);
      expect(context.failedAttempts.single.attemptNumber, first);

      for (var i = 0; i < 9; i++) {
        final number = context.beginAttempt(
          backend: PlaybackBackend.iosMpvEdr,
          outputKind: VideoOutputKind.iosEdr,
          candidateLabel: '候选 $i',
        );
        context.recordFailure(
          PlaybackFailedAttempt(
            attemptNumber: number,
            failure: RecoveryFailure.container,
            fallbackReason: PlaybackFallbackReason.profileUnsupported,
            stage: PlaybackAttemptStage.startup,
            detail: '失败 $i',
          ),
        );
      }
      expect(
        context.failedAttempts.length,
        PlaybackReportContext.maxFailedAttempts,
      );
      expect(context.failedAttempts.last.attemptNumber, 11);
      expect(context.lastFailedAttempt?.detail, '失败 8');
      expect(context.fallbackReasons.length, lessThanOrEqualTo(8));
    });

    test('上下文只保存受限脱敏文本', () {
      final context = PlaybackReportContext(
        sessionId: 8,
        requestedQuality: 125,
      );
      final number = context.beginAttempt(
        backend: PlaybackBackend.iosMpvEdr,
        outputKind: VideoOutputKind.iosEdr,
        candidateLabel: r'候选 C:\Users\Alice\sample.mov',
      );
      context.recordFailure(
        PlaybackFailedAttempt(
          attemptNumber: number,
          failure: RecoveryFailure.network,
          fallbackReason: PlaybackFallbackReason.sourceUnavailable,
          stage: PlaybackAttemptStage.runtime,
          detail:
              '地址 https://example.bilivideo.com/a.m3u8?token=leak\n'
              '路径 C:\\Users\\Alice\\a.mov\n'
              'Cookie: SESSDATA=leakvalue',
        ),
      );
      final failed = context.failedAttempts.single;
      expect(failed.detail, isNot(contains('http')));
      expect(failed.detail, isNot(contains('token')));
      expect(failed.detail, isNot(contains('SESSDATA')));
      expect(failed.detail, isNot(contains('leakvalue')));
      expect(failed.detail, isNot(contains('Alice')));
      expect(failed.detail, contains(DiagnosticsSanitizer.linkRedacted));
      expect(failed.detail, contains(DiagnosticsSanitizer.localPathRedacted));
      expect(failed.candidateLabel, isNot(contains('Alice')));
      expect(
        failed.candidateLabel,
        contains(DiagnosticsSanitizer.localPathRedacted),
      );
      expect(context.latestFailure, failed.detail);
    });

    test('单次打开耗时使用单调时钟并在冻结后保持不变', () async {
      final context = PlaybackReportContext(
        sessionId: 9,
        requestedQuality: 126,
      )..beginAttempt(
        backend: PlaybackBackend.avPlayerFormal,
        outputKind: VideoOutputKind.avPlayerLayer,
        candidateLabel: '系统原生候选',
      );
      expect(context.openDurationMs, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      context.freezeOpenDuration();
      final frozen = context.openDurationMs;
      expect(frozen, isNotNull);
      expect(frozen!, greaterThanOrEqualTo(0));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(context.openDurationMs, frozen);
      context.freezeOpenDuration();
      expect(context.openDurationMs, frozen);

      context.restartOpenTimer();
      expect(context.openDurationMs, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      context.freezeOpenDuration();
      final second = context.openDurationMs;
      expect(second, isNotNull);
      expect(second!, greaterThanOrEqualTo(0));
    });

    test('上下文字段接入报告并保持请求档与实际档', () {
      final context = PlaybackReportContext(
        sessionId: 12,
        requestedQuality: 126,
      );
      final first = context.beginAttempt(
        backend: PlaybackBackend.iosMpvEdr,
        outputKind: VideoOutputKind.iosEdr,
        candidateLabel: '杜比视界 8.1 动态映射',
      );
      context.recordFailure(
        PlaybackFailedAttempt(
          attemptNumber: first,
          failure: RecoveryFailure.container,
          fallbackReason: PlaybackFallbackReason.profileUnsupported,
          stage: PlaybackAttemptStage.startup,
          addressPhase: RecoveryAddressPhase.initial,
          backend: PlaybackBackend.iosMpvEdr,
          outputKind: VideoOutputKind.iosEdr,
          candidateLabel: '杜比视界 8.1 动态映射',
          detail: '当前内核不支持该封装格式',
        ),
      );
      final second = context.beginAttempt(
        backend: PlaybackBackend.texture,
        outputKind: VideoOutputKind.texture,
        candidateLabel: 'SDR 备用轨道',
        addressPhase: RecoveryAddressPhase.renewed,
      );
      context.freezeOpenDuration();
      final report = PlaybackReport(
        sessionId: context.sessionId,
        attemptNumber: second,
        requestedQuality: context.requestedQuality,
        actualQuality: 125,
        finalCandidateLabel: context.activeCandidateLabel,
        openDurationMs: context.openDurationMs,
        failedAttempts: context.failedAttempts,
        fallbackReasons: context.fallbackReasons,
        failureSummary: context.latestFailure,
      );
      final display = report.toDisplayText();
      final exported = report.toExportText();

      expect(display, contains('请求 126（杜比视界） → 实际 125（HDR 真彩）'));
      expect(display, contains('最终候选 SDR 备用轨道'));
      expect(display, contains('失败尝试'));
      expect(display, contains('尝试 $first'));
      expect(display, contains('初始地址'));
      expect(exported, contains('单次打开耗时'));
      expect(exported, isNot(contains('单次打开耗时 未确认')));
      expect(context.failedAttempts.single.failure, RecoveryFailure.container);
      expect(
        context.fallbackReasons.single.reason,
        PlaybackFallbackReason.profileUnsupported,
      );
    });

    test('新上下文隔离旧失败与计时', () {
      final old = PlaybackReportContext(sessionId: 1, requestedQuality: 126);
      final number = old.beginAttempt(
        backend: PlaybackBackend.iosMpvEdr,
        outputKind: VideoOutputKind.iosEdr,
        candidateLabel: '旧候选',
      );
      old
        ..recordFailure(
          PlaybackFailedAttempt(
            attemptNumber: number,
            failure: RecoveryFailure.decode,
            fallbackReason: PlaybackFallbackReason.profileUnsupported,
            stage: PlaybackAttemptStage.startup,
            detail: '旧失败',
          ),
        )
        ..freezeOpenDuration();

      final fresh = PlaybackReportContext(sessionId: 2, requestedQuality: 125);
      expect(fresh.failedAttempts, isEmpty);
      expect(fresh.fallbackReasons, isEmpty);
      expect(fresh.openDurationMs, isNull);
      expect(fresh.latestFailure, isNull);
      expect(
        fresh.beginAttempt(
          backend: PlaybackBackend.texture,
          outputKind: VideoOutputKind.texture,
          candidateLabel: '新候选',
        ),
        1,
      );
    });
  });
}
