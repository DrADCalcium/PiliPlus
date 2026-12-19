#if os(iOS)
import AVFoundation
import Flutter
import UIKit

/// The iOS side of `MpvSurfacePlugin`: registration, `UiKitView` creation,
/// the active screen's headroom, and suspending video output while the app
/// is in the background.
extension MpvSurfacePlugin {
  /// Registers the view factory and both channels, and returns the plugin.
  /// `MediaKitHdrPlugin.register(with:)` publishes it, which keeps it alive.
  /// The plugin subscribes to the `UIApplication` lifecycle notifications
  /// itself, so the app delegate needs no code for backgrounding.
  static func register(with registrar: FlutterPluginRegistrar) -> MpvSurfacePlugin {
    let plugin = MpvSurfacePlugin()
    registrar.register(plugin, withId: viewType)
    connectChannels(plugin, messenger: registrar.messenger())
    plugin.observeSystemNotifications()
    return plugin
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    let view = MpvHostView(frame: frame)
    adopt(view, viewId: viewId)
    return MpvPlatformView(hostView: view, arguments: args)
  }

  @objc func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  // MARK: Display

  private func observeSystemNotifications() {
    guard observers.isEmpty else { return }
    let center = NotificationCenter.default
    func observe(
      _ name: Notification.Name,
      _ action: @escaping (MpvSurfacePlugin, Notification) -> Void
    ) {
      observers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
          guard let self else { return }
          action(self, note)
        })
    }

    observe(UIApplication.didEnterBackgroundNotification) { plugin, _ in
      plugin.handleDidEnterBackground()
    }
    observe(UIApplication.willEnterForegroundNotification) { plugin, _ in
      plugin.handleWillEnterForeground()
    }
    observe(UIApplication.willResignActiveNotification) { plugin, _ in
      plugin.handleWillResignActive()
    }
    observe(UIApplication.didBecomeActiveNotification) { plugin, _ in
      plugin.handleDidBecomeActive()
    }
    observe(UIApplication.protectedDataWillBecomeUnavailableNotification) { plugin, _ in
      plugin.handleProtectedDataUnavailable()
    }
    observe(UIApplication.protectedDataDidBecomeAvailableNotification) { plugin, _ in
      plugin.scheduleDisplayRefresh()
    }
    observe(AVPlayer.eligibleForHDRPlaybackDidChangeNotification) { plugin, _ in
      plugin.handleDisplayCapabilityChanged()
    }
    let refreshing: [Notification.Name] = [
      UIScene.didActivateNotification, UIScene.willDeactivateNotification,
      UIScene.willConnectNotification, UIScene.didDisconnectNotification,
      UIWindow.didBecomeKeyNotification, UIScreen.brightnessDidChangeNotification,
      UIScreen.didConnectNotification,
    ]
    for name in refreshing {
      observe(name) { plugin, _ in plugin.scheduleDisplayRefresh() }
    }
    observe(UIScreen.modeDidChangeNotification) { plugin, _ in
      plugin.handleDisplayModeChanged()
    }
    observe(UIScreen.didDisconnectNotification) { plugin, note in
      plugin.handleScreenDisconnected(note.object as? UIScreen)
    }
  }

  /// Before a surface exists, accept only an unambiguous foreground window.
  /// A connected external display alone does not mean it hosts the player.
  private func playbackScreen() -> UIScreen? {
    let hosts = attachedViews.compactMap { view -> UIScreen? in
      guard let window = view.window else { return nil }
      return window.windowScene?.screen ?? window.screen
    }
    if let first = hosts.first {
      return hosts.allSatisfy { $0 === first } ? first : nil
    }
    let screens = UIApplication.shared.connectedScenes.compactMap { scene -> UIScreen? in
      guard let scene = scene as? UIWindowScene, scene.activationState == .foregroundActive,
        scene.windows.contains(where: { $0.isKeyWindow }) else { return nil }
      return scene.screen
    }
    guard let first = screens.first, screens.allSatisfy({ $0 === first }) else { return nil }
    return first
  }

  /// Lifecycle state from notifications, falling back to UIKit before the
  /// first notification arrives. Main only.
  func isApplicationActive() -> Bool {
    if let tracked = trackedApplicationActive { return tracked }
    return UIApplication.shared.applicationState == .active
  }

  /// Clears every attached layer's frame latch and EDR commit cache. Also
  /// bumps `displayEpoch` so Dart discards its old observation immediately,
  /// even when the field values (for example a screen mode change) look the
  /// same. Main only.
  func invalidateAttachedDisplayEvidence(reason: String) {
    displayEpoch += 1
    log("invalidate display evidence: \(reason)")
    for view in attachedViews {
      view.resetLayerEvidence()
    }
  }

  private func setDisplayActive(_ active: Bool, reason: String) {
    trackedApplicationActive = active
    if !active {
      invalidatePendingRestores()
    }
    if lastTrackedDisplayActive != active {
      lastTrackedDisplayActive = active
      invalidateAttachedDisplayEvidence(reason: reason)
    }
    updateDisplayRefresh()
  }

  /// Coalesces the notifications UIKit posts while moving a window or scene.
  /// Runs the actual work asynchronously so main stays responsive.
  func scheduleDisplayRefresh() {
    guard !displayRefreshScheduled else { return }
    displayRefreshScheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.displayRefreshScheduled = false
      for view in self.attachedViews {
        view.updateDrawableSize()
        view.commitEdrState()
      }
      _ = self.currentScreenInfo()
      self.updateDisplayRefresh()
      self.restoreSuspendedVideoIfReady(reason: "显示上下文刷新")
      self.reportDisplay(onlyIfChanged: true)
    }
  }

  func currentScreenInfo() -> DisplayInfo? {
    let active = isApplicationActive()
    var info = DisplayInfo(edrHeadroom: nil, potentialHeadroom: nil, screenName: "Unknown")
    info.osVersion = UIDevice.current.systemVersion
    info.active = active
    info.eligible = AVPlayer.eligibleForHDRPlayback
    // Format flags describe AVFoundation availability, never DV profile verification.
    let modes = AVPlayer.availableHDRModes
    info.hdr10 = modes.contains(.hdr10)
    info.hlg = modes.contains(.hlg)
    info.dolbyVision = modes.contains(.dolbyVision)

    if lastTrackedDisplayActive == nil {
      lastTrackedDisplayActive = active
    } else if lastTrackedDisplayActive != active {
      lastTrackedDisplayActive = active
      if !active { invalidatePendingRestores() }
      invalidateAttachedDisplayEvidence(reason: active ? "回到前台" : "应用不在前台")
      updateDisplayRefresh()
    }

    if active {
      if let screen = playbackScreen() {
        if lastScreen == nil || pendingNewScreenGeneration || screen !== lastScreen {
          lastScreen = screen
          pendingNewScreenGeneration = false
          screenGeneration += 1
          invalidateAttachedDisplayEvidence(reason: "屏幕已变化")
        }
        info.screenID = screenGeneration
        info.screenName = screen === UIScreen.main ? "Built-in Display" : "External Display"
        if #available(iOS 16.0, *) {
          info.edrHeadroom = Double(screen.currentEDRHeadroom)
          info.potentialHeadroom = Double(screen.potentialEDRHeadroom)
        }
      } else if lastScreen != nil || pendingNewScreenGeneration {
        lastScreen = nil
        pendingNewScreenGeneration = false
        screenGeneration += 1
        invalidateAttachedDisplayEvidence(reason: "当前窗口所在屏幕未确认")
      }
    }
    info.displayEpoch = displayEpoch
    return info
  }

  // MARK: Backgrounding & foregrounding

  /// Suspends every attached mpv video output when the app enters the
  /// background so Metal rendering stops before iOS terminates background GPU
  /// work. The off-main queue detaches and polls `current-vo`; a UIKit
  /// background task grants time for it. The main thread does not block.
  /// Runs on the main thread.
  func handleDidEnterBackground() {
    setDisplayActive(false, reason: "应用进入后台")
    resetAttachedCommittedEdr()
    scheduleDisplayRefresh()

    let attached = attachedHandles()
    beginBackgroundSuspension(attached)
    guard !attached.isEmpty else { return }

    let endTask = suspension.endBackgroundTask
    var taskId: UIBackgroundTaskIdentifier = .invalid
    let finishTask: () -> Void = {
      guard taskId != .invalid else { return }
      let id = taskId
      taskId = .invalid
      endTask(id)
    }

    taskId = suspension.beginBackgroundTask("\(Self.queueLabel).background-detach") {
      DispatchQueue.main.async(execute: finishTask)
    }

    let handles = attached.compactMap { OpaquePointer(bitPattern: $0) }
    queue.async {
      // Stop every output first so no handle keeps rendering while another drains.
      for handle in handles {
        self.set(handle, "vid", "no")
      }
      for handle in handles {
        let cleared = self.poll(timeout: Self.detachTimeout) {
          (self.api.getString(handle, "current-vo") ?? "").isEmpty
        }
        if !cleared {
          self.log(
            "background detach timed out after \(Self.detachTimeout)s waiting for current-vo to clear"
          )
        }
      }
      DispatchQueue.main.async(execute: finishTask)
    }
  }

  /// 回到前台但尚未激活时只刷新显示上下文，不提前把应用标为活跃，
  /// 也不提前恢复视频输出。等真正激活或窗口恢复后再按有效窗口重评。
  func handleWillEnterForeground() {
    scheduleDisplayRefresh()
  }

  func handleWillResignActive() {
    setDisplayActive(false, reason: "应用不在前台")
    scheduleDisplayRefresh()
  }

  func handleDidBecomeActive() {
    setDisplayActive(true, reason: "回到前台")
    endBackgroundSuspension()
    resetAttachedCommittedEdr()
    scheduleDisplayRefresh()
    restoreSuspendedVideoIfReady(reason: "应用已激活")
  }

  /// Marks one handle suspended while the app is backgrounded and drops any
  /// queued foreground restore for it.
  func markSuspended(_ handleValue: Int) {
    lifecycleLock.lock()
    defer { lifecycleLock.unlock() }
    pendingRestores.removeValue(forKey: handleValue)
    suspension.mark(handleValue)
  }

  /// Clears suspension and any pending restore when a handle is released or
  /// replaced, so stale queued work cannot revive it.
  func clearSuspension(for handleValue: Int) {
    lifecycleLock.lock()
    defer { lifecycleLock.unlock() }
    pendingRestores.removeValue(forKey: handleValue)
    suspension.clear(handleValue)
  }

  private func beginBackgroundSuspension(_ handles: [Int]) {
    lifecycleLock.lock()
    defer { lifecycleLock.unlock() }
    pendingRestores.removeAll()
    suspension.setInBackground(true)
    for handleValue in handles {
      suspension.mark(handleValue)
    }
  }

  private func endBackgroundSuspension() {
    lifecycleLock.lock()
    defer { lifecycleLock.unlock() }
    suspension.setInBackground(false)
  }

  /// Drops queued restores without clearing the handles' suspension marks,
  /// so the next real activation or window return retries them.
  private func invalidatePendingRestores() {
    lifecycleLock.lock()
    defer { lifecycleLock.unlock() }
    pendingRestores.removeAll()
  }

  /// Restores only suspended handles whose host view is still attached and
  /// drawable in a window while the app is actually active. A handle without
  /// a window stays suspended so a late window can re-evaluate it; a released
  /// handle has no attached view and is never restored. Main thread only.
  func restoreSuspendedVideoIfReady(reason: String) {
    guard isApplicationActive() else { return }
    var seen: Set<Int> = []
    var pending: [(handleValue: Int, handle: OpaquePointer, token: UUID)] = []
    lifecycleLock.lock()
    for view in attachedViews {
      guard let handleValue = view.attachedHandle, !seen.contains(handleValue),
        suspension.isSuspended(handleValue),
        pendingRestores[handleValue] == nil,
        view.window != nil,
        view.bounds.width > 0,
        view.bounds.height > 0,
        let handle = OpaquePointer(bitPattern: handleValue)
      else { continue }
      seen.insert(handleValue)
      let token = UUID()
      pendingRestores[handleValue] = token
      pending.append((handleValue: handleValue, handle: handle, token: token))
    }
    lifecycleLock.unlock()
    guard !pending.isEmpty else { return }
    log("restore suspended video output (\(reason)): \(pending.count) handle(s)")
    queue.async {
      for item in pending {
        self.lifecycleLock.lock()
        let valid = self.pendingRestores[item.handleValue] == item.token
        if valid {
          self.pendingRestores.removeValue(forKey: item.handleValue)
          self.suspension.clear(item.handleValue)
        }
        self.lifecycleLock.unlock()
        guard valid else { continue }
        self.set(item.handle, "vid", "auto")
      }
    }
  }

  func handleProtectedDataUnavailable() {
    invalidateAttachedDisplayEvidence(reason: "屏幕锁定")
    scheduleDisplayRefresh()
  }

  func handleDisplayModeChanged() {
    // A mode change alters the effective display context even if the screen
    // object is the same; give it a new generation so Dart treats it like a
    // screen migration instead of a transient brightness fluctuation.
    screenGeneration += 1
    invalidateAttachedDisplayEvidence(reason: "屏幕模式变化")
    scheduleDisplayRefresh()
  }

  func handleDisplayCapabilityChanged() {
    invalidateAttachedDisplayEvidence(reason: "显示能力已变化")
    scheduleDisplayRefresh()
  }

  func handleScreenDisconnected(_ screen: UIScreen?) {
    let affected =
      screen != nil
      && (screen === lastScreen
        || attachedViews.contains { ($0.window?.windowScene?.screen ?? $0.window?.screen) === screen })
    if affected {
      pendingNewScreenGeneration = true
      invalidateAttachedDisplayEvidence(reason: "外接屏已断开")
    }
    scheduleDisplayRefresh()
  }

  private func resetAttachedCommittedEdr() {
    for view in attachedViews { view.resetLayerEvidence() }
  }

  /// Each attached handle once, in view order.
  private func attachedHandles() -> [Int] {
    var handles: [Int] = []
    var seen: Set<Int> = []
    for view in attachedViews {
      if let handleValue = view.attachedHandle, seen.insert(handleValue).inserted {
        handles.append(handleValue)
      }
    }
    return handles
  }
}
#endif
