#if os(iOS)
import AVFoundation
import AVKit
import UIKit

/// 系统 AVPlayer 图层的画中画控制。只绑定创建时指定的会话和宿主图层，
/// 所有状态只在主线程变化。启动请求被接受不等于已经进入系统画中画，
/// 只有代理的 didStart 回调才把 active 置为 true。
@available(iOS 15.0, *)
final class AVPlayerPictureInPicture: NSObject {
  enum StopReason {
    case app
    case foreground
    case viewUnbound
    case layerChanged
    case release
    case failure
  }

  private enum State: String {
    case idle
    case requested
    case starting
    case active
    case stopping
  }

  private enum TimeoutStage {
    case request
    case start
    case stop
  }

  private struct PendingRestore {
    let requestId: Int
    let completion: (Bool) -> Void
  }

  private static let requestTimeout: TimeInterval = 2
  private static let startTimeout: TimeInterval = 5
  private static let stopTimeout: TimeInterval = 3
  private static let restoreTimeout: TimeInterval = 3
  private static var nextRestoreRequestId: Int = 0

  let sessionId: Int
  private(set) weak var host: AVPlayerHostView?
  private weak var session: AVPlaybackSession?
  private weak var boundLayer: AVPlayerLayer?
  private let hostIdentity: ObjectIdentifier
  private let layerIdentity: ObjectIdentifier
  private let emit: ([String: Any]) -> Void
  private var onInvalidated: ((AVPlayerPictureInPicture) -> Void)?
  private var onHoldingChanged: ((Bool) -> Void)?

  private var controller: AVPictureInPictureController?
  private var possibleObservation: NSKeyValueObservation?
  private var observers: [NSObjectProtocol] = []
  private var timeoutWork: DispatchWorkItem?
  private var timeoutStage: TimeoutStage?
  private var restoreTimeoutWork: DispatchWorkItem?
  private var pendingRestore: PendingRestore?

  private var state: State = .idle
  private var requested = false
  private var starting = false
  private var active = false
  private var holding = false
  private var stopRequested = false
  private var stopReason: StopReason?
  private var restoreSucceeded = false
  private var enteredBackground = false
  private weak var backgroundScene: UIScene?
  private(set) var invalidated = false

  init?(
    session: AVPlaybackSession,
    host: AVPlayerHostView,
    emit: @escaping ([String: Any]) -> Void,
    onInvalidated: @escaping (AVPlayerPictureInPicture) -> Void,
    onHoldingChanged: @escaping (Bool) -> Void
  ) {
    self.sessionId = session.id
    self.session = session
    self.host = host
    self.boundLayer = host.playerLayer
    self.hostIdentity = ObjectIdentifier(host)
    self.layerIdentity = ObjectIdentifier(host.playerLayer)
    self.emit = emit
    self.onInvalidated = onInvalidated
    self.onHoldingChanged = onHoldingChanged
    super.init()

    let createdController: AVPictureInPictureController? =
      AVPictureInPictureController(playerLayer: host.playerLayer)
    guard let controller = createdController else { return nil }
    controller.delegate = self
    controller.canStartPictureInPictureAutomaticallyFromInline = false
    self.controller = controller

    possibleObservation = controller.observe(
      \.isPictureInPicturePossible, options: [.new]
    ) { [weak self] _, _ in
      DispatchQueue.main.async {
        self?.possibleChanged()
      }
    }

    let center = NotificationCenter.default
    observers = [
      center.addObserver(
        forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main
      ) { [weak self] notification in
        guard let self, !self.invalidated, self.isCurrentPeer(),
          let scene = notification.object as? UIScene,
          let hostScene = self.host?.window?.windowScene,
          scene === hostScene
        else { return }
        // 开始或停止画中画本身也会切换前后台，只记录真正进入后台。
        if UIApplication.shared.applicationState == .background {
          self.enteredBackground = true
          self.backgroundScene = scene
        }
      },
      center.addObserver(
        forName: UIScene.didActivateNotification, object: nil, queue: .main
      ) { [weak self] notification in
        guard let self, !self.invalidated, self.isCurrentPeer(),
          let scene = notification.object as? UIScene,
          let hostScene = self.host?.window?.windowScene,
          scene === hostScene,
          self.enteredBackground,
          let backgroundScene = self.backgroundScene,
          backgroundScene === scene
        else { return }
        self.enteredBackground = false
        self.backgroundScene = nil
        if self.state == .requested || self.state == .starting || self.state == .active {
          _ = self.requestStop(reason: .foreground)
        }
      },
    ]
  }

  deinit {
    timeoutWork?.cancel()
    restoreTimeoutWork?.cancel()
    if let pending = pendingRestore {
      pendingRestore = nil
      pending.completion(false)
    }
    possibleObservation?.invalidate()
    observers.forEach { NotificationCenter.default.removeObserver($0) }
    controller?.delegate = nil
  }

  // MARK: Identity and snapshots

  func matches(session: AVPlaybackSession, host: AVPlayerHostView) -> Bool {
    guard !invalidated, let currentHost = self.host, currentHost === host,
      let currentLayer = boundLayer, let currentSession = self.session,
      currentSession === session, currentSession.id == sessionId,
      ObjectIdentifier(host) == hostIdentity,
      ObjectIdentifier(host.playerLayer) == layerIdentity,
      host.playerLayer === currentLayer,
      host.boundSession == sessionId,
      host.playerLayer.player === session.player
    else { return false }
    return true
  }

  private func isCurrentPeer() -> Bool {
    guard !invalidated, let session, let host, !session.released,
      session.id == sessionId, let layer = boundLayer,
      host.boundSession == sessionId,
      ObjectIdentifier(host) == hostIdentity,
      ObjectIdentifier(host.playerLayer) == layerIdentity,
      host.playerLayer === layer,
      host.playerLayer.player === session.player
    else { return false }
    return true
  }

  private func isLayerReady() -> Bool {
    guard let session, let host, !session.released,
      host.boundSession == sessionId,
      host.playerLayer.player === session.player,
      host.window != nil,
      host.bounds.width > 0, host.bounds.height > 0,
      host.playerLayer.isReadyForDisplay,
      session.player.currentItem != nil
    else { return false }
    return true
  }

  private func isHostRestoredVisible() -> Bool {
    guard let host, !host.isHidden, host.alpha > 0,
      let window = host.window, !window.isHidden,
      host.bounds.width > 0, host.bounds.height > 0
    else { return false }
    return true
  }

  private static func makeRestoreRequestId() -> Int {
    nextRestoreRequestId += 1
    return nextRestoreRequestId
  }

  func snapshot() -> [String: Any] {
    let supported = AVPictureInPictureController.isPictureInPictureSupported()
    let alive = !invalidated && session != nil && session?.released == false
    return [
      "available": supported && alive,
      "possible": alive ? (controller?.isPictureInPicturePossible ?? false) : false,
      "active": active,
      "requested": requested,
      "state": state.rawValue,
      "layerReady": isLayerReady(),
    ]
  }

  static func idleSnapshot(available: Bool) -> [String: Any] {
    return [
      "available": available,
      "possible": false,
      "active": false,
      "requested": false,
      "state": State.idle.rawValue,
      "layerReady": false,
    ]
  }

  private func emitState(closed: Bool) {
    guard !invalidated, let session, !session.released else { return }
    var values = snapshot()
    values["session"] = sessionId
    values["event"] = "pip"
    values["closed"] = closed
    emit(values)
  }

  private func emitIdleEvent(closed: Bool) {
    guard !invalidated, let session, !session.released else { return }
    emit([
      "session": sessionId,
      "event": "pip",
      "available": AVPictureInPictureController.isPictureInPictureSupported(),
      "possible": false,
      "active": false,
      "requested": false,
      "state": State.idle.rawValue,
      "layerReady": isLayerReady(),
      "closed": closed,
    ])
  }

  private func emitError(code: String, message: String) {
    guard !invalidated, let session, !session.released else { return }
    emit([
      "session": sessionId,
      "event": "pipError",
      "code": code,
      "message": message,
    ])
  }

  private func emitRestore(requestId: Int) {
    guard !invalidated, let session, !session.released else { return }
    emit([
      "session": sessionId,
      "event": "pipRestore",
      "requestId": requestId,
    ])
  }

  private func updateHolding(_ value: Bool) {
    guard holding != value else { return }
    holding = value
    onHoldingChanged?(value)
  }

  // MARK: Commands

  /// 只接受启动请求，不把 active 置为 true。返回 true 只代表请求已受理。
  func requestStart() -> Bool {
    guard !invalidated, isCurrentPeer(), isLayerReady(), state == .idle,
      AVPictureInPictureController.isPictureInPictureSupported(),
      let controller
    else { return false }

    requested = true
    stopRequested = false
    stopReason = nil
    restoreSucceeded = false
    state = .requested
    updateHolding(true)
    emitState(closed: false)

    if controller.isPictureInPicturePossible {
      beginStart()
    } else {
      scheduleTimeout(after: Self.requestTimeout, stage: .request)
    }
    return true
  }

  @discardableResult
  func requestStop(reason: StopReason = .app) -> Bool {
    guard !invalidated else { return false }
    if !isCurrentPeer() {
      invalidate(emit: false, reason: .layerChanged)
      return true
    }

    switch state {
    case .idle:
      updateHolding(false)
      return true
    case .requested:
      cancelTimeout()
      requested = false
      state = .idle
      updateHolding(false)
      emitState(closed: false)
      return true
    case .starting, .active:
      stopRequested = true
      if stopReason == nil { stopReason = reason }
      state = .stopping
      emitState(closed: false)
      if let controller, controller.isPictureInPictureActive {
        controller.stopPictureInPicture()
      }
      scheduleTimeout(after: Self.stopTimeout, stage: .stop)
      return true
    case .stopping:
      return true
    }
  }

  /// 只接受当前等待中的恢复请求。匹配后无论成功失败都只调用一次系统完成回调；
  /// 只有实际确认恢复成功才把 restoreSucceeded 置为 true。
  @discardableResult
  func confirmRestore(requestId: Int, restored: Bool) -> Bool {
    guard let pending = pendingRestore, pending.requestId == requestId else {
      return false
    }
    let confirmed =
      restored && !invalidated && isCurrentPeer() && isHostRestoredVisible()
    restoreSucceeded = confirmed
    restoreTimeoutWork?.cancel()
    restoreTimeoutWork = nil
    pendingRestore = nil
    pending.completion(confirmed)
    return true
  }

  private func settlePendingRestore(_ restored: Bool) -> Bool {
    guard let pending = pendingRestore else { return false }
    restoreSucceeded = restored
    pendingRestore = nil
    restoreTimeoutWork?.cancel()
    restoreTimeoutWork = nil
    pending.completion(restored)
    return true
  }

  private func beginStart() {
    guard !invalidated, requested, !starting, state == .requested,
      isCurrentPeer(), isLayerReady(), let controller
    else {
      if !invalidated, requested, !starting, state == .requested {
        cancelTimeout()
        requested = false
        state = .idle
        updateHolding(false)
        emitError(code: "layer", message: "当前视频图层尚未就绪")
        emitState(closed: false)
      }
      return
    }

    cancelTimeout()
    starting = true
    state = .starting
    emitState(closed: false)
    scheduleTimeout(after: Self.startTimeout, stage: .start)
    controller.startPictureInPicture()
  }

  private func possibleChanged() {
    guard !invalidated, isCurrentPeer() else { return }
    let possible = controller?.isPictureInPicturePossible ?? false
    if requested && !starting && state == .requested && possible {
      beginStart()
      return
    }
    emitState(closed: false)
  }

  // MARK: Timeouts

  private func scheduleTimeout(after delay: TimeInterval, stage: TimeoutStage) {
    cancelTimeout()
    timeoutStage = stage
    let work = DispatchWorkItem { [weak self] in
      self?.timeoutFired()
    }
    timeoutWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }

  private func cancelTimeout() {
    timeoutWork?.cancel()
    timeoutWork = nil
    timeoutStage = nil
  }

  private func scheduleRestoreTimeout(requestId: Int) {
    restoreTimeoutWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.restoreTimeoutFired(requestId: requestId)
    }
    restoreTimeoutWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.restoreTimeout, execute: work)
  }

  private func restoreTimeoutFired(requestId: Int) {
    guard let pending = pendingRestore, pending.requestId == requestId else { return }
    restoreTimeoutWork = nil
    _ = settlePendingRestore(false)
  }

  private func timeoutFired() {
    guard !invalidated, isCurrentPeer(), let stage = timeoutStage else { return }
    timeoutWork = nil
    timeoutStage = nil

    switch stage {
    case .request:
      guard requested && !starting && state == .requested else { return }
      requested = false
      state = .idle
      updateHolding(false)
      emitError(code: "timeout", message: "画中画尚不可用")
      emitState(closed: false)
    case .start:
      guard (starting && state == .starting) || state == .stopping else { return }
      let wasStopRequested = stopRequested
      requested = false
      starting = false
      active = false
      state = .idle
      stopRequested = false
      stopReason = nil
      restoreSucceeded = false
      updateHolding(false)
      if !wasStopRequested {
        emitError(code: "timeout", message: "画中画启动超时")
      }
      emitState(closed: false)
      invalidate(emit: false, reason: .failure)
    case .stop:
      guard state == .stopping else { return }
      let wasStopRequested = stopRequested
      requested = false
      starting = false
      active = false
      state = .idle
      stopRequested = false
      stopReason = nil
      restoreSucceeded = false
      updateHolding(false)
      if wasStopRequested {
        emitError(code: "stopTimeout", message: "画中画停止超时")
      }
      emitState(closed: false)
      invalidate(emit: false, reason: .failure)
    }
  }

  // MARK: Teardown

  /// 使该控制器彻底失效：停掉系统画中画、取消计时器、清理 KVO 与代理。
  /// `emit` 为 true 时在清理前发送最后一次非活动状态。
  func invalidate(emit shouldEmit: Bool, reason: StopReason) {
    guard !invalidated else { return }
    let shouldAnnounce = shouldEmit && (active || requested || state != .idle)
    if shouldAnnounce {
      emitIdleEvent(closed: false)
    }

    invalidated = true
    cancelTimeout()
    restoreTimeoutWork?.cancel()
    restoreTimeoutWork = nil
    possibleObservation?.invalidate()
    possibleObservation = nil
    observers.forEach { NotificationCenter.default.removeObserver($0) }
    observers.removeAll()
    controller?.delegate = nil
    controller?.canStartPictureInPictureAutomaticallyFromInline = false
    if controller?.isPictureInPictureActive == true {
      controller?.stopPictureInPicture()
    }
    controller = nil

    requested = false
    starting = false
    active = false
    state = .idle
    stopRequested = false
    stopReason = nil
    restoreSucceeded = false
    enteredBackground = false
    backgroundScene = nil
    updateHolding(false)
    _ = settlePendingRestore(false)

    let callback = onInvalidated
    onInvalidated = nil
    onHoldingChanged = nil
    callback?(self)
  }
}

// MARK: - AVPictureInPictureControllerDelegate

@available(iOS 15.0, *)
extension AVPlayerPictureInPicture: AVPictureInPictureControllerDelegate {
  func pictureInPictureControllerWillStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    guard pictureInPictureController === controller, !invalidated, isCurrentPeer() else { return }
    if state == .requested {
      starting = true
      state = .starting
      emitState(closed: false)
    }
  }

  func pictureInPictureControllerDidStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    guard pictureInPictureController === controller, !invalidated, isCurrentPeer() else {
      if pictureInPictureController.isPictureInPictureActive {
        pictureInPictureController.stopPictureInPicture()
      }
      return
    }
    cancelTimeout()
    starting = false
    requested = false
    active = true
    if stopRequested || state == .stopping {
      state = .stopping
      emitState(closed: false)
      if pictureInPictureController.isPictureInPictureActive {
        pictureInPictureController.stopPictureInPicture()
      }
      scheduleTimeout(after: Self.stopTimeout, stage: .stop)
    } else {
      state = .active
      emitState(closed: false)
    }
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    guard pictureInPictureController === controller, !invalidated, isCurrentPeer() else { return }
    let wasStopRequested = stopRequested
    cancelTimeout()
    requested = false
    starting = false
    active = false
    state = .idle
    stopRequested = false
    stopReason = nil
    restoreSucceeded = false
    updateHolding(false)
    if !wasStopRequested {
      let code = (error as NSError).code
      emitError(code: "startFailed", message: "画中画启动失败 (\(code))")
    }
    emitState(closed: false)
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:
      @escaping (Bool) -> Void
  ) {
    guard pictureInPictureController === controller, !invalidated, isCurrentPeer() else {
      _ = settlePendingRestore(false)
      completionHandler(false)
      return
    }
    _ = settlePendingRestore(false)
    guard pictureInPictureController === controller, !invalidated, isCurrentPeer() else {
      completionHandler(false)
      return
    }
    var completed = false
    let finish: (Bool) -> Void = { value in
      guard !completed else { return }
      completed = true
      completionHandler(value)
    }
    let requestId = Self.makeRestoreRequestId()
    restoreSucceeded = false
    pendingRestore = PendingRestore(requestId: requestId, completion: finish)
    scheduleRestoreTimeout(requestId: requestId)
    emitRestore(requestId: requestId)
  }

  func pictureInPictureControllerDidStopPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    guard pictureInPictureController === controller, !invalidated, isCurrentPeer() else { return }
    cancelTimeout()
    // 未被确认成功的恢复（拒绝、超时或未完成）都按用户关闭窗口处理，
    // 只有实际恢复成功或应用主动停止才发送 closed=false。
    _ = settlePendingRestore(false)
    let closed = !restoreSucceeded && !stopRequested
    requested = false
    starting = false
    active = false
    state = .idle
    stopRequested = false
    stopReason = nil
    restoreSucceeded = false
    updateHolding(false)
    emitState(closed: closed)
  }
}
#endif
