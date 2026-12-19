import AVKit
import media_kit_libs_ios_video
import CoreImage
import Flutter
import UIKit

/// SDR PiP accepts a Swift-owned IOSurface (negative session key) or a
/// legacy media_kit texture. HDR PiP remains owned by AVPlayer.
///
/// mpv renders into `CVPixelBuffer`s owned by a `FlutterTexture` that is
/// private to media_kit_video, so the engine's texture registry is hooked to
/// map texture ids to textures and to get notified of new frames. Frames of the
/// tracked texture are copied and fed to an `AVSampleBufferDisplayLayer`, which
/// is used as the PiP content source (iOS 15+). 纹理失效、被替换或注销后不再
/// 读取旧帧；无纹理的 HDR / 系统播放器后端必须走 `piliplus/avplayer`。
final class PipPlugin: NSObject, FlutterPlugin {
  private static let channelName = "com.example.piliplus/pip"
  /// 与 `AVPlayerPlugin` 共用的后端占用通知，纹理画中画与系统画中画互斥。
  private static let backendNotification = Notification.Name("piliplus.ios-pip.backend")

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = PipPlugin(channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
    TextureTracker.install(on: registrar.textures())
  }

  private let channel: FlutterMethodChannel
  private var _session: AnyObject?
  private var systemPiPHeld = false
  private var textureHeld = false
  private var backendObserver: NSObjectProtocol?
  private let frameLock = NSLock()
  private var pendingFrames = [Int64: UInt64]()
  private var frameDrainScheduled = false

  @available(iOS 15.0, *)
  private var session: PipSession? {
    get { _session as? PipSession }
    set { _session = newValue }
  }

  private init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
    TextureTracker.onFrameAvailable = { [weak self] textureId, generation in
      guard #available(iOS 15.0, *), let self else { return }
      self.scheduleFrameAvailable(textureId: textureId, generation: generation)
    }
    TextureTracker.onTextureInvalidated = { [weak self] textureId, generation in
      guard let self else { return }
      if Thread.isMainThread {
        self.textureInvalidated(textureId, generation: generation)
      } else {
        DispatchQueue.main.async { [weak self] in
          self?.textureInvalidated(textureId, generation: generation)
        }
      }
    }
    PiliNativeFrames.onFrame = TextureTracker.onFrameAvailable
    PiliNativeFrames.onClose = TextureTracker.onTextureInvalidated
    backendObserver = NotificationCenter.default.addObserver(
      forName: PipPlugin.backendNotification, object: nil, queue: .main
    ) { [weak self] notification in
      guard let self,
        let info = notification.userInfo,
        info["backend"] as? String == "system",
        let held = info["held"] as? Bool
      else { return }
      self.systemPiPHeld = held
      if held, self.session != nil {
        self.tearDown(error: "已切换到系统画中画")
      }
    }
    postTextureHeld(false, force: true)
  }

  deinit {
    if let backendObserver {
      NotificationCenter.default.removeObserver(backendObserver)
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard #available(iOS 15.0, *) else {
      result(call.method == "isAvailable" ? false : nil)
      return
    }
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "isAvailable":
      result(AVPictureInPictureController.isPictureInPictureSupported())
    case "enter":
      guard let textureId = (args["textureId"] as? NSNumber)?.int64Value else {
        result(FlutterError(code: "ARGS", message: "textureId is required", details: nil))
        return
      }
      if systemPiPHeld {
        tearDown(error: "请先退出系统画中画")
        result(nil)
        return
      }
      guard let generation = TextureTracker.generation(for: textureId) else {
        tearDown(error: "当前没有可用的视频纹理")
        result(nil)
        return
      }
      let session: PipSession
      if let current = self.session, !current.isInvalidated,
        current.textureId == textureId,
        current.textureGeneration == generation
      {
        session = current
      } else {
        tearDown()
        if textureId < 0 { PiliNativeFrames.observe(textureId) }
        session = PipSession(textureId: textureId, textureGeneration: generation) {
          [weak self] method, arguments in
          self?.channel.invokeMethod(method, arguments: arguments)
        }
        session.onStop = { [weak self, weak session] in
          // Keep the session alive while armed for auto-enter.
          guard let self, let session, self.session === session,
            !session.autoEnter
          else { return }
          self.tearDown()
        }
        self.session = session
      }
      postTextureHeld(true)
      session.configure(
        width: (args["width"] as? NSNumber)?.doubleValue ?? 16,
        height: (args["height"] as? NSNumber)?.doubleValue ?? 9
      )
      session.update(args)
      if args["autoEnter"] as? Bool == true {
        session.autoEnter = true
      } else {
        session.start()
      }
      result(nil)
    case "update":
      if let current = session {
        if current.isCurrentTexture {
          current.update(args)
        } else {
          tearDown(error: "视频纹理已失效")
        }
      }
      result(nil)
    case "disableAutoEnter":
      if let current = session {
        if !current.isCurrentTexture {
          tearDown(error: "视频纹理已失效")
        } else {
          current.autoEnter = false
          if !current.isActive {
            tearDown()
          }
        }
      }
      result(nil)
    case "dispose":
      tearDown()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func postTextureHeld(_ held: Bool, force: Bool = false) {
    guard force || held != textureHeld else { return }
    textureHeld = held
    NotificationCenter.default.post(
      name: PipPlugin.backendNotification, object: nil,
      userInfo: ["backend": "texture", "held": held])
  }

  @available(iOS 15.0, *)
  private func scheduleFrameAvailable(textureId: Int64, generation: UInt64) {
    if Thread.isMainThread {
      handleFrameAvailable(textureId: textureId, generation: generation)
      return
    }
    frameLock.lock()
    pendingFrames[textureId] = generation
    let shouldSchedule = !frameDrainScheduled
    if shouldSchedule {
      frameDrainScheduled = true
    }
    frameLock.unlock()
    guard shouldSchedule else { return }
    DispatchQueue.main.async { [weak self] in
      self?.drainPendingFrames()
    }
  }

  @available(iOS 15.0, *)
  private func drainPendingFrames() {
    frameLock.lock()
    let pending = pendingFrames
    pendingFrames.removeAll(keepingCapacity: true)
    frameDrainScheduled = false
    frameLock.unlock()
    for (textureId, generation) in pending {
      handleFrameAvailable(textureId: textureId, generation: generation)
    }
  }

  @available(iOS 15.0, *)
  private func handleFrameAvailable(textureId: Int64, generation: UInt64) {
    guard let current = session,
      current.textureId == textureId,
      current.textureGeneration == generation,
      current.isCurrentTexture
    else { return }
    current.frameAvailable()
  }

  private func textureInvalidated(_ textureId: Int64, generation: UInt64) {
    guard #available(iOS 15.0, *), let current = session,
      current.textureId == textureId,
      current.textureGeneration == generation
    else { return }
    tearDown(error: "视频纹理已失效")
  }

  @available(iOS 15.0, *)
  private func tearDown(error: String? = nil) {
    let hadSession = session != nil
    if let session {
      session.invalidate(reason: error)
      self.session = nil
    }
    if !hadSession, let error {
      channel.invokeMethod(
        "onStateChanged", arguments: ["active": false, "error": error])
    }
    postTextureHeld(false)
  }
}

// MARK: - Session

@available(iOS 15.0, *)
private final class PipSession: NSObject {
  /// Upper bound of the longest side of the frames sent to PiP.
  private static let maxDimension = 1920.0
  /// Frame interval used while armed for auto-enter but not yet in PiP.
  private static let idleFrameInterval = 0.25

  let textureId: Int64
  let textureGeneration: UInt64
  var onStop: (() -> Void)?
  private(set) var isActive = false

  var autoEnter = false {
    didSet { updateAutoEnter() }
  }

  private let sendEvent: (String, Any?) -> Void
  private let sourceView: SampleBufferView
  private let displayLayer: AVSampleBufferDisplayLayer
  private let timebase: CMTimebase
  private var controller: AVPictureInPictureController!
  private var possibleObservation: NSKeyValueObservation?
  private var observers: [NSObjectProtocol] = []
  private var enteredBackground = false

  private var isPlaying = false
  private var isLive = false
  private var speed = 1.0
  private var duration = CMTime.zero
  private var pendingStart = false
  private var stopRequested = false
  private var restoring = false
  /// Whether to leave the app once PiP has started, see `start()`.
  private var backgroundOnStart = false
  private var frameInFlight = false
  private var lastFrameTime: CFTimeInterval = 0
  /// Whether a frame has been enqueued, PiP shows a black window otherwise.
  private var hasFrame = false
  private var startTimeout: DispatchWorkItem?
  private let invalidatedLock = NSLock()
  private var _invalidated = false

  var isInvalidated: Bool {
    invalidatedLock.lock()
    defer { invalidatedLock.unlock() }
    return _invalidated
  }

  var isCurrentTexture: Bool {
    !isInvalidated
      && TextureTracker.isCurrent(
        textureId: textureId, generation: textureGeneration)
  }

  // Accessed on `frameQueue` only.
  private let frameQueue = DispatchQueue(label: "com.example.piliplus.pip.frame")
  private let ciContext = CIContext(options: [
    .workingColorSpace: NSNull(),
    .outputColorSpace: NSNull(),
    .cacheIntermediates: false,
  ])
  private var pool: CVPixelBufferPool?
  private var poolSize = CGSize.zero
  private var formatDescription: CMVideoFormatDescription?
  /// Size of the PiP window in pixels, zero until known.
  private var renderSize = CGSize.zero

  init(
    textureId: Int64, textureGeneration: UInt64,
    sendEvent: @escaping (String, Any?) -> Void
  ) {
    let sourceView = SampleBufferView()
    let displayLayer = sourceView.layer as! AVSampleBufferDisplayLayer
    displayLayer.videoGravity = .resizeAspect
    var timebase: CMTimebase?
    CMTimebaseCreateWithSourceClock(
      allocator: kCFAllocatorDefault,
      sourceClock: CMClockGetHostTimeClock(),
      timebaseOut: &timebase
    )
    // Drives the progress shown in the PiP window.
    displayLayer.controlTimebase = timebase

    self.textureId = textureId
    self.textureGeneration = textureGeneration
    self.sendEvent = sendEvent
    self.sourceView = sourceView
    self.displayLayer = displayLayer
    self.timebase = timebase!
    super.init()

    controller = AVPictureInPictureController(
      contentSource: .init(sampleBufferDisplayLayer: displayLayer, playbackDelegate: self)
    )
    controller.delegate = self
    controller.canStartPictureInPictureAutomaticallyFromInline = false
    possibleObservation = controller.observe(\.isPictureInPicturePossible) {
      [weak self] _, _ in
      DispatchQueue.main.async {
        guard let self, !self.isInvalidated else { return }
        self.startIfPending()
      }
    }
    // The video is shown inline again once the app is back in the foreground.
    // Starting PiP also posts foreground notifications, and stopping it is
    // ignored until the scene is active, hence `didActivate` after background.
    observers = [
      NotificationCenter.default.addObserver(
        forName: UIScene.didEnterBackgroundNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        // Also posted while active when PiP stops.
        if UIApplication.shared.applicationState == .background {
          self?.enteredBackground = true
        }
      },
      NotificationCenter.default.addObserver(
        forName: UIScene.didActivateNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        guard let self, self.enteredBackground else { return }
        self.enteredBackground = false
        if self.controller.isPictureInPictureActive {
          self.stopRequested = true
          self.controller.stopPictureInPicture()
        }
      },
    ]
  }

  /// Places the (hidden) source layer where the player usually is, so the
  /// system's start/stop animation roughly matches the inline video.
  func configure(width: Double, height: Double) {
    guard !isInvalidated, isCurrentTexture, let window = Self.hostWindow() else { return }
    if sourceView.superview !== window {
      // Below the Flutter view: it must be in the window, but not visible.
      window.insertSubview(sourceView, at: 0)
    }
    let aspectRatio = width > 0 && height > 0 ? width / height : 16 / 9
    let bounds = window.bounds
    var size = CGSize(width: bounds.width, height: bounds.width / aspectRatio)
    if size.height > bounds.height {
      size = CGSize(width: bounds.height * aspectRatio, height: bounds.height)
    }
    let y =
      bounds.height > bounds.width
      ? window.safeAreaInsets.top : (bounds.height - size.height) / 2
    sourceView.frame = CGRect(
      x: (bounds.width - size.width) / 2,
      y: y,
      width: size.width,
      height: size.height
    )
    frameAvailable(force: true)
  }

  func update(_ args: [String: Any]) {
    guard !isInvalidated, isCurrentTexture else { return }
    if let value = args["isPlaying"] as? Bool { isPlaying = value }
    if let value = args["isLive"] as? Bool { isLive = value }
    if let value = (args["duration"] as? NSNumber)?.int64Value {
      duration = CMTime(value: value, timescale: 1000)
    }
    if let value = (args["speed"] as? NSNumber)?.doubleValue { speed = value }
    if let position = (args["position"] as? NSNumber)?.int64Value {
      let isBuffering = args["isBuffering"] as? Bool ?? false
      CMTimebaseSetRateAndAnchorTime(
        timebase,
        rate: isPlaying && !isBuffering ? speed : 0,
        anchorTime: CMTime(value: position, timescale: 1000),
        immediateSourceTime: CMClockGetTime(CMClockGetHostTimeClock())
      )
    }
    controller.invalidatePlaybackState()
  }

  /// Enters PiP and then leaves the app, so that the video only plays in the
  /// PiP window, as on Android where the whole activity becomes the window.
  func start() {
    guard !isInvalidated, !controller.isPictureInPictureActive else { return }
    pendingStart = true
    backgroundOnStart = true
    startIfPending()
    // Give up if PiP doesn't become possible shortly, so a stale request
    // doesn't start PiP unexpectedly later.
    guard pendingStart else { return }
    startTimeout?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self, !self.isInvalidated, self.pendingStart else { return }
      self.pendingStart = false
      self.backgroundOnStart = false
      self.startTimeout = nil
      self.sendEvent("onStateChanged", ["active": false, "error": "PiP is not possible"])
      self.onStop?()
    }
    startTimeout = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
  }

  private func startIfPending() {
    guard !isInvalidated, pendingStart, hasFrame, isCurrentTexture,
      controller.isPictureInPicturePossible
    else { return }
    pendingStart = false
    startTimeout?.cancel()
    startTimeout = nil
    controller.startPictureInPicture()
  }

  private func updateAutoEnter() {
    // AVKit may start PiP as soon as the app goes to background.
    guard !isInvalidated else { return }
    controller.canStartPictureInPictureAutomaticallyFromInline =
      autoEnter && hasFrame && isCurrentTexture
  }

  func invalidate(reason: String? = nil) {
    invalidatedLock.lock()
    if _invalidated {
      invalidatedLock.unlock()
      return
    }
    _invalidated = true
    invalidatedLock.unlock()
    if textureId < 0 { PiliNativeFrames.observe(nil) }

    if autoEnter { autoEnter = false }
    pendingStart = false
    backgroundOnStart = false
    startTimeout?.cancel()
    startTimeout = nil
    possibleObservation?.invalidate()
    possibleObservation = nil
    observers.forEach(NotificationCenter.default.removeObserver)
    observers.removeAll()
    controller.canStartPictureInPictureAutomaticallyFromInline = false
    controller.delegate = nil
    if controller.isPictureInPictureActive {
      controller.stopPictureInPicture()
    }
    let wasActive = isActive
    isActive = false
    if wasActive || reason != nil {
      var values: [String: Any] = ["active": false]
      if let reason { values["error"] = reason }
      sendEvent("onStateChanged", values as Any)
    }
    // The content source retains its playback delegate (`self`).
    controller.contentSource = nil
    sourceView.removeFromSuperview()
  }

  // MARK: Frames

  /// Must be called on the main thread.
  func frameAvailable(force: Bool = false) {
    guard !isInvalidated, !frameInFlight, isCurrentTexture else { return }
    let now = CACurrentMediaTime()
    if !force && !isActive && now - lastFrameTime < Self.idleFrameInterval {
      return
    }
    let sourceBuffer: CVPixelBuffer?
    if textureId < 0 {
      sourceBuffer = PiliNativeFrames.buffer(for: textureId, generation: textureGeneration)
    } else {
      sourceBuffer = TextureTracker.texture(for: textureId, generation: textureGeneration)?
        .copyPixelBuffer()?.takeRetainedValue()
    }
    guard let source = sourceBuffer else { return }
    lastFrameTime = now
    frameInFlight = true
    // The source buffer is reused by mpv a few frames later, so it is copied
    // (and downscaled if needed) instead of being handed to the layer as is.
    frameQueue.async { [weak self] in
      guard let self else { return }
      var enqueued = false
      if !self.isInvalidated, self.isCurrentTexture,
        let copy = self.copy(source),
        !self.isInvalidated, self.isCurrentTexture,
        let sampleBuffer = self.makeSampleBuffer(copy),
        !self.isInvalidated, self.isCurrentTexture
      {
        enqueued = self.enqueue(sampleBuffer)
      }
      DispatchQueue.main.async {
        guard !self.isInvalidated else { return }
        self.frameInFlight = false
        if enqueued && !self.hasFrame {
          self.hasFrame = true
          self.updateAutoEnter()
          self.startIfPending()
        }
      }
    }
  }

  private func copy(_ source: CVPixelBuffer) -> CVPixelBuffer? {
    let sourceWidth = Double(CVPixelBufferGetWidth(source))
    let sourceHeight = Double(CVPixelBufferGetHeight(source))
    guard sourceWidth > 0, sourceHeight > 0 else { return nil }
    var scale = min(1, Self.maxDimension / max(sourceWidth, sourceHeight))
    if renderSize.width > 0 && renderSize.height > 0 {
      // No need for more pixels than the PiP window has.
      scale = min(
        scale,
        max(renderSize.width / sourceWidth, renderSize.height / sourceHeight)
      )
    }
    let size = CGSize(
      width: (sourceWidth * scale).rounded(),
      height: (sourceHeight * scale).rounded()
    )

    if pool == nil || poolSize != size {
      pool = nil
      poolSize = size
      let attributes: [CFString: Any] = [
        kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey: Int(size.width),
        kCVPixelBufferHeightKey: Int(size.height),
        kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
        kCVPixelBufferMetalCompatibilityKey: true,
      ]
      CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool)
    }
    guard let pool else { return nil }

    var output: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &output)
    guard let output else { return nil }

    var image = CIImage(cvPixelBuffer: source)
    if scale < 1 {
      image = image.transformed(
        by: CGAffineTransform(
          scaleX: size.width / sourceWidth,
          y: size.height / sourceHeight
        )
      )
    }
    ciContext.render(image, to: output)
    return output
  }

  private func makeSampleBuffer(_ pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
    let matches =
      formatDescription.map {
        CMVideoFormatDescriptionMatchesImageBuffer($0, imageBuffer: pixelBuffer)
      } ?? false
    if !matches {
      formatDescription = nil
      CMVideoFormatDescriptionCreateForImageBuffer(
        allocator: nil,
        imageBuffer: pixelBuffer,
        formatDescriptionOut: &formatDescription
      )
    }
    guard let formatDescription else { return nil }

    var timing = CMSampleTimingInfo(
      duration: .invalid,
      presentationTimeStamp: CMTimebaseGetTime(timebase),
      decodeTimeStamp: .invalid
    )
    var sampleBuffer: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(
      allocator: nil,
      imageBuffer: pixelBuffer,
      formatDescription: formatDescription,
      sampleTiming: &timing,
      sampleBufferOut: &sampleBuffer
    )
    guard let sampleBuffer else { return nil }

    // Frames are already paced by mpv.
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(
      sampleBuffer,
      createIfNecessary: true
    ), CFArrayGetCount(attachments) > 0 {
      let dict = unsafeBitCast(
        CFArrayGetValueAtIndex(attachments, 0),
        to: CFMutableDictionary.self
      )
      CFDictionarySetValue(
        dict,
        Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
        Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
      )
    }
    return sampleBuffer
  }

  private func enqueue(_ sampleBuffer: CMSampleBuffer) -> Bool {
    if #available(iOS 17.0, *) {
      let renderer = displayLayer.sampleBufferRenderer
      if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {
        renderer.flush()
      }
      renderer.enqueue(sampleBuffer)
      return renderer.status != .failed
    } else {
      if displayLayer.status == .failed || displayLayer.requiresFlushToResumeDecoding {
        displayLayer.flush()
      }
      displayLayer.enqueue(sampleBuffer)
      return displayLayer.status != .failed
    }
  }

  /// Same as the home gesture. There is no public API for this, `suspend` is
  /// a private method of `UIApplication`.
  private static func moveToBackground() {
    UIControl().sendAction(#selector(URLSessionTask.suspend), to: UIApplication.shared, for: nil)
  }

  private static func hostWindow() -> UIWindow? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
    return windows.first { $0.rootViewController is FlutterViewController }
      ?? windows.first { $0.isKeyWindow }
  }
}

@available(iOS 15.0, *)
extension PipSession: AVPictureInPictureControllerDelegate {
  func pictureInPictureControllerWillStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    guard !isInvalidated else { return }
    isActive = true
    stopRequested = false
    restoring = false
    frameAvailable(force: true)
    sendEvent("onStateChanged", ["active": true])
  }

  func pictureInPictureControllerDidStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    guard !isInvalidated else { return }
    if backgroundOnStart {
      backgroundOnStart = false
      Self.moveToBackground()
    }
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    guard !isInvalidated else { return }
    isActive = false
    backgroundOnStart = false
    let code = (error as NSError).code
    sendEvent("onStateChanged", ["active": false, "error": "画中画启动失败 (\(code))"])
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.isInvalidated else { return }
      self.onStop?()
    }
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:
      @escaping (Bool) -> Void
  ) {
    guard !isInvalidated else {
      completionHandler(true)
      return
    }
    restoring = true
    completionHandler(true)
  }

  func pictureInPictureControllerDidStopPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    guard !isInvalidated else { return }
    isActive = false
    // Neither restored nor stopped by the app: closed from the PiP window.
    let closed = !restoring && !stopRequested
    stopRequested = false
    restoring = false
    sendEvent("onStateChanged", ["active": false, "closed": closed])
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.isInvalidated else { return }
      self.onStop?()
    }
  }
}

@available(iOS 15.0, *)
extension PipSession: AVPictureInPictureSampleBufferPlaybackDelegate {
  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    setPlaying playing: Bool
  ) {
    isPlaying = playing
    CMTimebaseSetRate(timebase, rate: playing ? speed : 0)
    pictureInPictureController.invalidatePlaybackState()
    sendEvent("setPlaying", playing)
  }

  func pictureInPictureControllerTimeRangeForPlayback(
    _ pictureInPictureController: AVPictureInPictureController
  ) -> CMTimeRange {
    if isLive || !(duration.seconds > 0) {
      return CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    return CMTimeRange(start: .zero, duration: duration)
  }

  func pictureInPictureControllerIsPlaybackPaused(
    _ pictureInPictureController: AVPictureInPictureController
  ) -> Bool {
    !isPlaying
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    didTransitionToRenderSize newRenderSize: CMVideoDimensions
  ) {
    // Reported in points.
    let scale = max(sourceView.traitCollection.displayScale, 1)
    let size = CGSize(
      width: Double(newRenderSize.width) * scale,
      height: Double(newRenderSize.height) * scale
    )
    frameQueue.async { [weak self] in
      self?.renderSize = size
      DispatchQueue.main.async { self?.frameAvailable(force: true) }
    }
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    skipByInterval skipInterval: CMTime,
    completion completionHandler: @escaping () -> Void
  ) {
    let target = CMTimeClampToRange(
      CMTimeAdd(CMTimebaseGetTime(timebase), skipInterval),
      range: CMTimeRange(start: .zero, duration: duration)
    )
    CMTimebaseSetTime(timebase, time: target)
    sendEvent("skip", Int((skipInterval.seconds * 1000).rounded()))
    completionHandler()
  }

  func pictureInPictureControllerShouldProhibitBackgroundAudioPlayback(
    _ pictureInPictureController: AVPictureInPictureController
  ) -> Bool {
    false
  }
}

private final class SampleBufferView: UIView {
  override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
}

// MARK: - Texture tracking

/// Hooks the engine's `FlutterTextureRegistry` to keep track of registered
/// textures and to observe their frame updates. 线程安全；锁内只读写登记表，
/// 不调用 Flutter 原始方法或回调。
private enum TextureTracker {
  private final class Entry {
    weak var value: FlutterTexture?
    let generation: UInt64
    init(_ value: FlutterTexture, generation: UInt64) {
      self.value = value
      self.generation = generation
    }
  }

  private static let lock = NSLock()
  private static var textures = [Int64: Entry]()
  private static var nextGeneration: UInt64 = 0
  private static var installed = false
  private static var frameCallback: ((Int64, UInt64) -> Void)?
  private static var invalidatedCallback: ((Int64, UInt64) -> Void)?

  static var onFrameAvailable: ((Int64, UInt64) -> Void)? {
    get {
      lock.lock()
      defer { lock.unlock() }
      return frameCallback
    }
    set {
      lock.lock()
      frameCallback = newValue
      lock.unlock()
    }
  }

  static var onTextureInvalidated: ((Int64, UInt64) -> Void)? {
    get {
      lock.lock()
      defer { lock.unlock() }
      return invalidatedCallback
    }
    set {
      lock.lock()
      invalidatedCallback = newValue
      lock.unlock()
    }
  }

  static func texture(for textureId: Int64, generation: UInt64) -> FlutterTexture? {
    lock.lock()
    defer { lock.unlock() }
    guard let entry = textures[textureId], entry.generation == generation else { return nil }
    return entry.value
  }

  static func generation(for textureId: Int64) -> UInt64? {
    if textureId < 0 { return PiliNativeFrames.generation(for: textureId) }
    lock.lock()
    defer { lock.unlock() }
    guard let entry = textures[textureId], entry.value != nil else { return nil }
    return entry.generation
  }

  static func isCurrent(textureId: Int64, generation: UInt64) -> Bool {
    if textureId < 0 { return PiliNativeFrames.generation(for: textureId) == generation }
    lock.lock()
    defer { lock.unlock() }
    guard let entry = textures[textureId], entry.generation == generation else {
      return false
    }
    return entry.value != nil
  }

  static func install(on registry: FlutterTextureRegistry) {
    guard let cls = object_getClass(registry) else { return }
    lock.lock()
    if installed {
      lock.unlock()
      return
    }
    installed = true
    lock.unlock()

    let registerSelector = NSSelectorFromString("registerTexture:")
    hook(cls, registerSelector) { original in
      typealias Function = @convention(c) (AnyObject, Selector, AnyObject) -> Int64
      let function = unsafeBitCast(original, to: Function.self)
      let block: @convention(block) (AnyObject, AnyObject) -> Int64 = { this, texture in
        let textureId = function(this, registerSelector, texture)
        let newTexture = texture as? FlutterTexture
        var oldGeneration: UInt64?
        var callback: ((Int64, UInt64) -> Void)?
        Self.lock.lock()
        oldGeneration = Self.textures[textureId]?.generation
        Self.textures = Self.textures.filter { $0.value.value != nil }
        if let newTexture {
          Self.nextGeneration &+= 1
          Self.textures[textureId] = Entry(newTexture, generation: Self.nextGeneration)
        } else {
          Self.textures.removeValue(forKey: textureId)
        }
        if oldGeneration != nil {
          callback = Self.invalidatedCallback
        }
        Self.lock.unlock()
        if let oldGeneration, let callback {
          callback(textureId, oldGeneration)
        }
        return textureId
      }
      return unsafeBitCast(block, to: AnyObject.self)
    }

    let unregisterSelector = NSSelectorFromString("unregisterTexture:")
    hook(cls, unregisterSelector) { original in
      typealias Function = @convention(c) (AnyObject, Selector, Int64) -> Void
      let function = unsafeBitCast(original, to: Function.self)
      let block: @convention(block) (AnyObject, Int64) -> Void = { this, textureId in
        var invalidatedGeneration: UInt64?
        var callback: ((Int64, UInt64) -> Void)?
        Self.lock.lock()
        if let entry = Self.textures.removeValue(forKey: textureId) {
          invalidatedGeneration = entry.generation
          callback = Self.invalidatedCallback
        }
        Self.lock.unlock()
        function(this, unregisterSelector, textureId)
        if let invalidatedGeneration, let callback {
          callback(textureId, invalidatedGeneration)
        }
      }
      return unsafeBitCast(block, to: AnyObject.self)
    }

    let frameAvailableSelector = NSSelectorFromString("textureFrameAvailable:")
    hook(cls, frameAvailableSelector) { original in
      typealias Function = @convention(c) (AnyObject, Selector, Int64) -> Void
      let function = unsafeBitCast(original, to: Function.self)
      let block: @convention(block) (AnyObject, Int64) -> Void = { this, textureId in
        var info: (UInt64, (Int64, UInt64) -> Void)?
        Self.lock.lock()
        if let entry = Self.textures[textureId], entry.value != nil,
          let callback = Self.frameCallback
        {
          info = (entry.generation, callback)
        }
        Self.lock.unlock()
        function(this, frameAvailableSelector, textureId)
        if let info {
          info.1(textureId, info.0)
        }
      }
      return unsafeBitCast(block, to: AnyObject.self)
    }
  }

  private static func hook(
    _ cls: AnyClass,
    _ selector: Selector,
    _ makeBlock: (IMP) -> AnyObject
  ) {
    guard let method = class_getInstanceMethod(cls, selector) else {
      NSLog("PipPlugin: \(cls) does not respond to \(selector)")
      return
    }
    let imp = imp_implementationWithBlock(makeBlock(method_getImplementation(method)))
    // Add an override if the method is inherited, so the superclass is untouched.
    if !class_addMethod(cls, selector, imp, method_getTypeEncoding(method)) {
      method_setImplementation(method, imp)
    }
  }
}
