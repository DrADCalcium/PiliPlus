import 'package:PiliPlus/plugin/pl_player/hdr/playback_policy.dart';
import 'package:PiliPlus/plugin/pl_player/hdr/recovery_ledger.dart';
import 'package:PiliPlus/plugin/pl_player/output/dash/dash_transport.dart';
import 'package:flutter_test/flutter_test.dart';

RecoveryCandidate _candidate({
  required String trackId,
  VideoOutputKind output = VideoOutputKind.iosEdr,
  String colorProcessing = 'hdr:125',
  String label = '独立 HDR 真彩 125',
}) => RecoveryCandidate(
  playback: PlaybackCandidate(null, output),
  track: RecoveryTrack(
    videoTrackId: trackId,
    videoCodec: 'hev1',
    videoCodeId: '12',
  ),
  colorProcessing: colorProcessing,
  label: label,
);

void main() {
  late RecoveryLedger ledger;
  late RecoveryCandidate hdr125;
  late RecoveryCandidate sdr;

  setUp(() {
    ledger = RecoveryLedger()..beginContent('content-1', capabilityVersion: 0);
    hdr125 = _candidate(trackId: '125', label: '独立 HDR 真彩 125');
    sdr = _candidate(
      trackId: '80',
      output: VideoOutputKind.texture,
      colorProcessing: 'sdr:80',
      label: 'SDR 纹理输出',
    );
  });

  test('分片校验失败不会提示网络断开、封禁格式或消耗续期次数', () {
    for (final failure in [
      RecoveryFailure.fromDash(DashFailureKind.contentMismatch, null),
      RecoveryFailure.fromDash(DashFailureKind.upstreamStatus, 416),
    ]) {
      expect(failure, RecoveryFailure.integrity);
      expect(failure.isFormat, isFalse);
    }
    for (final status in [401, 403, 404, 410]) {
      expect(
        RecoveryFailure.fromDash(DashFailureKind.upstreamStatus, status),
        RecoveryFailure.expired,
      );
    }
    expect(
      RecoveryFailure.fromDash(DashFailureKind.upstreamTimeout, null),
      RecoveryFailure.network,
    );
    final ticket = ledger.markStable(ledger.startChain([sdr])!)!;
    final decision = ledger.recordFailure(
      ticket,
      RecoveryFailure.integrity,
      hasBackupAddress: true,
      transportBudgetConsumed: true,
    );
    expect(decision.action, RecoveryAction.exhausted);
    expect(decision.reason, '分片内容校验失败，已无可用候选');
    expect(ledger.isBlocked(sdr), isFalse);
    expect(ledger.consumeTrackRenewal(ticket.key.track), isTrue);
  });

  test('锁屏重建只轮换已出画凭据，不重置同轨预算，旧回调无效', () {
    final initial = ledger.startChain([hdr125, sdr])!;
    expect(ledger.reopenAfterSuspension(initial), isNull);
    final backup = ledger.recordFailure(
      initial,
      RecoveryFailure.network,
      hasBackupAddress: true,
    ).next!;
    final stable = ledger.markStable(backup)!;
    expect(ledger.consumeTrackRenewal(stable.key.track), isTrue);

    final reopened = ledger.reopenAfterSuspension(stable)!;
    expect(reopened.key, stable.key);
    expect(reopened.candidate, same(hdr125));
    expect(reopened.addressPhase, RecoveryAddressPhase.backup);
    expect(reopened.attemptNumber, stable.attemptNumber);
    expect(ledger.recordFor(hdr125)?.candidateAttempts, 1);
    expect(ledger.recordFor(hdr125)?.addressAttempts, 1);
    expect(ledger.consumeTrackRenewal(stable.key.track), isFalse);
    expect(ledger.reopenAfterSuspension(stable), isNull);
    expect(ledger.reopenAfterSuspension(reopened), isNull);
    expect(ledger.recordFailure(stable, RecoveryFailure.output).accepted, isFalse);
    expect(ledger.cancel(stable), isFalse);
    expect(ledger.isBlocked(hdr125), isFalse);

    final decision = ledger.recordFailure(
      reopened,
      RecoveryFailure.network,
      hasBackupAddress: true,
    );
    expect(decision.action, RecoveryAction.exhausted);
    expect(ledger.isBlocked(hdr125), isFalse);
  });

  test('系统路线重开后传输仍失败，按原策略进入备用输出', () {
    final system = _candidate(
      trackId: '125',
      output: VideoOutputKind.avPlayerLayer,
    );
    final first = ledger.markStable(ledger.startChain([system, hdr125])!)!;
    final reopened = ledger.reopenAfterSuspension(first)!;
    final decision = ledger.recordFailure(
      reopened,
      RecoveryFailure.network,
      transportBudgetConsumed: true,
    );
    expect(decision.action, RecoveryAction.nextCandidate);
    expect(decision.next?.candidate, same(hdr125));
    expect(ledger.isBlocked(system), isFalse);
  });

  test('重建成功后可经历下一次挂起，切换内容后不能再重开旧条目', () {
    final first = ledger.markStable(ledger.startChain([hdr125])!)!;
    final second = ledger.markStable(ledger.reopenAfterSuspension(first)!)!;
    final third = ledger.markStable(ledger.reopenAfterSuspension(second)!)!;
    expect(ledger.recordFor(hdr125)?.candidateAttempts, 1);
    ledger.beginContent('content-2', capabilityVersion: 0);
    expect(ledger.reopenAfterSuspension(third), isNull);
  });

  test('格式或输出失败后，自动 startChain 跳过已失败候选并进入终态', () {
    final first = ledger.startChain([hdr125]);
    expect(first, isNotNull);
    final decision = ledger.recordFailure(first!, RecoveryFailure.output);
    expect(decision.action, RecoveryAction.exhausted);
    expect(decision.terminal, isTrue);
    expect(ledger.isBlocked(hdr125), isTrue);

    final blocked = ledger.startChain([hdr125]);

    expect(blocked, isNull);
    expect(ledger.isTerminal, isTrue);
    expect(ledger.terminalReason, '所有候选播放组合均不可用');
  });

  test('显式 retrySelection 允许先前失败的 125 HDR 重新尝试', () {
    final first = ledger.startChain([hdr125]);
    expect(first, isNotNull);
    ledger.recordFailure(first!, RecoveryFailure.container);
    expect(ledger.isBlocked(hdr125), isTrue);

    final retried = ledger.retrySelection([hdr125]);

    expect(retried, isNotNull);
    expect(retried!.key, ledger.keyFor(hdr125));
    expect(retried.candidate, same(hdr125));
    expect(ledger.isBlocked(hdr125), isFalse);
    expect(ledger.isTerminal, isFalse);
    expect(ledger.hasActiveAttempt, isTrue);
    expect(ledger.recordFor(hdr125)?.blocked, isFalse);
  });

  test('显式重选新链内再次失败不循环，并推进到下一个候选或终态', () {
    final first = ledger.startChain([hdr125, sdr]);
    expect(first, isNotNull);
    final next = ledger.recordFailure(first!, RecoveryFailure.output);
    expect(next.action, RecoveryAction.nextCandidate);
    expect(next.next, isNotNull);
    final stopped = ledger.recordFailure(next.next!, RecoveryFailure.decode);
    expect(stopped.action, RecoveryAction.exhausted);
    expect(stopped.terminal, isTrue);
    expect(ledger.isBlocked(hdr125), isTrue);
    expect(ledger.isBlocked(sdr), isTrue);

    final retried = ledger.retrySelection([hdr125, sdr]);
    expect(retried, isNotNull);
    expect(retried!.key, ledger.keyFor(hdr125));

    final retriedNext = ledger.recordFailure(
      retried,
      RecoveryFailure.output,
    );
    expect(retriedNext.action, RecoveryAction.nextCandidate);
    expect(retriedNext.next, isNotNull);
    expect(retriedNext.next!.key, ledger.keyFor(sdr));

    final retriedStopped = ledger.recordFailure(
      retriedNext.next!,
      RecoveryFailure.output,
    );
    expect(retriedStopped.action, RecoveryAction.exhausted);
    expect(retriedStopped.terminal, isTrue);

    expect(ledger.startChain([hdr125, sdr]), isNull);
    expect(ledger.isTerminal, isTrue);
  });

  test('显式重选只清理选中候选，其他未选中候选的失败记录保持不变', () {
    final sdrAttempt = ledger.startChain([sdr]);
    expect(sdrAttempt, isNotNull);
    ledger.recordFailure(sdrAttempt!, RecoveryFailure.container);
    final hdrAttempt = ledger.startChain([hdr125]);
    expect(hdrAttempt, isNotNull);
    ledger.recordFailure(hdrAttempt!, RecoveryFailure.output);
    expect(ledger.isBlocked(sdr), isTrue);
    expect(ledger.isBlocked(hdr125), isTrue);

    final retried = ledger.retrySelection([hdr125]);

    expect(retried, isNotNull);
    expect(retried!.key, ledger.keyFor(hdr125));
    expect(ledger.isBlocked(hdr125), isFalse);
    expect(ledger.isBlocked(sdr), isTrue);
    expect(ledger.recordFor(sdr)?.blocked, isTrue);
    expect(ledger.recordFor(sdr)?.lastFailure, RecoveryFailure.container);
  });

  test('显式重选不清空自动能力重置计数', () {
    ledger.beginContent('content-1', capabilityVersion: 0);
    expect(ledger.observeCapabilityVersion(1, confirmed: true), isTrue);
    expect(ledger.observeCapabilityVersion(2, confirmed: true), isTrue);
    expect(ledger.capabilityResetCount, 2);

    final first = ledger.startChain([hdr125]);
    expect(first, isNotNull);
    ledger.recordFailure(first!, RecoveryFailure.output);

    final retried = ledger.retrySelection([hdr125]);
    expect(retried, isNotNull);
    expect(ledger.capabilityResetCount, 2);
    expect(ledger.capabilityVersion, 2);
    expect(ledger.observeCapabilityVersion(3, confirmed: true), isFalse);
  });

  test('显式重试 retry 仍保留全量清空语义', () {
    final sdrAttempt = ledger.startChain([sdr]);
    expect(sdrAttempt, isNotNull);
    ledger.recordFailure(sdrAttempt!, RecoveryFailure.container);

    final retried = ledger.retry(candidates: [hdr125]);

    expect(retried, isNotNull);
    expect(retried!.key, ledger.keyFor(hdr125));
    expect(ledger.isBlocked(sdr), isFalse);
    expect(ledger.recordFor(sdr), isNull);
  });
}
