#if os(iOS)
import Flutter
import Metal
import QuartzCore
import UIKit

/// A drawable may be acquired or dropped without being presented. This
/// latch belongs to one layer, never to a global player or a new session.
private final class VideoMetalLayer: CAMetalLayer {
  private let lock = NSLock()
  private var presented = false
  private var timestampConfirmed = false
  // Incremented whenever the layer is rebound or leaves the foreground so a
  // late presented callback from the old swapchain cannot confirm a new one.
  private var generation = 0
  // 脱敏诊断计数，受 `lock` 保护，`resetPresentation()` 时归零。
  private var drawableAcquiredCount = 0
  private var drawableNilCount = 0
  private var presentedCallbackCount = 0
  private var droppedCallbackCount = 0
  private var staleCallbackCount = 0

  /// 对交换链 drawable 的弱引用，避免诊断记录本身持有或耗尽交换链。
  private final class WeakDrawable {
    weak var value: CAMetalDrawable?
    let initialTime: CFTimeInterval

    init(_ value: CAMetalDrawable) {
      self.value = value
      initialTime = value.presentedTime
    }
  }

  /// 仅记录当前 generation 最近取得的 drawable 弱引用，受 `lock` 保护。
  private var recentDrawables: [WeakDrawable] = []

  private static let maxRecentDrawables = 3
  private static let maxCount = Int.max - 1

  private static func bump(_ value: Int) -> Int {
    value < maxCount ? value + 1 : maxCount
  }

  struct Counters {
    var drawableAcquired: Int
    var drawableNil: Int
    var presentedCallbacks: Int
    var droppedCallbacks: Int
    var staleCallbacks: Int
    var generation: Int
  }

  struct PresentationSample {
    var presented: Bool
    var drawableLiveCount: Int
    var positivePresentedTimeCount: Int
    var presentationSource: String
    var counters: Counters
  }

  private func countersLocked() -> Counters {
    Counters(
      drawableAcquired: drawableAcquiredCount,
      drawableNil: drawableNilCount,
      presentedCallbacks: presentedCallbackCount,
      droppedCallbacks: droppedCallbackCount,
      staleCallbacks: staleCallbackCount,
      generation: generation)
  }

  /// 清理已释放的弱引用并返回当前仍存活的 drawable，调用时须持有 `lock`。
  private func liveDrawablesLocked() -> [(CAMetalDrawable, CFTimeInterval)] {
    recentDrawables.removeAll { $0.value == nil }
    return recentDrawables.compactMap { record in
      guard let drawable = record.value else { return nil }
      return (drawable, record.initialTime)
    }
  }

  var hasPresentedFrame: Bool {
    presentationSample.presented
  }

  /// 在锁外读取仍存活 drawable 的 `presentedTime`，随后复查 generation，
  /// 避免把旧交换链的时间戳误算到当前 generation。
  var presentationSample: PresentationSample {
    lock.lock()
    let startGeneration = generation
    let live = liveDrawablesLocked()
    let liveCount = live.count
    lock.unlock()

    var positiveTimestamps = 0
    for (drawable, initialTime) in live {
      // Reusing an object that still reports its old time is not a new frame.
      let time = drawable.presentedTime
      if time.isFinite && time > 0 && time > initialTime { positiveTimestamps += 1 }
    }

    lock.lock()
    let sameGeneration = generation == startGeneration
    if sameGeneration && positiveTimestamps > 0 {
      timestampConfirmed = true
    }
    let timestampPresented = sameGeneration && timestampConfirmed
    let counters = countersLocked()
    let callbackPresented = sameGeneration && presented
    let currentLiveCount = sameGeneration ? liveCount : liveDrawablesLocked().count
    lock.unlock()

    let source: String
    if callbackPresented {
      source = "callback"
    } else if timestampPresented {
      source = "timestamp"
    } else {
      source = "none"
    }
    return PresentationSample(
      presented: callbackPresented || timestampPresented,
      drawableLiveCount: currentLiveCount,
      positivePresentedTimeCount: timestampPresented ? positiveTimestamps : 0,
      presentationSource: source,
      counters: counters)
  }

  func resetPresentation() {
    lock.lock()
    presented = false
    timestampConfirmed = false
    generation = Self.bump(generation)
    recentDrawables.removeAll()
    drawableAcquiredCount = 0
    drawableNilCount = 0
    presentedCallbackCount = 0
    droppedCallbackCount = 0
    staleCallbackCount = 0
    lock.unlock()
  }

  override func nextDrawable() -> CAMetalDrawable? {
    // 在可能阻塞的 `super.nextDrawable()` 之前捕获 generation，防止阻塞期间
    // 发生 reset 后把新取得的 drawable 记到旧代次或反过来。
    lock.lock()
    let acquiredGeneration = generation
    let needsEvidence = !presented && !timestampConfirmed
    lock.unlock()
    guard let drawable = super.nextDrawable() else {
      lock.lock()
      if generation == acquiredGeneration {
        drawableNilCount = Self.bump(drawableNilCount)
      }
      lock.unlock()
      return nil
    }
    let record = needsEvidence ? WeakDrawable(drawable) : nil
    lock.lock()
    if generation == acquiredGeneration {
      drawableAcquiredCount = Self.bump(drawableAcquiredCount)
      if let record {
        recentDrawables.removeAll { $0.value == nil || $0.value === drawable }
        recentDrawables.append(record)
        if recentDrawables.count > Self.maxRecentDrawables {
          recentDrawables.removeFirst(recentDrawables.count - Self.maxRecentDrawables)
        }
      }
    }
    lock.unlock()
    if let initialTime = record?.initialTime {
      drawable.addPresentedHandler { [weak self] frame in
        guard let self else { return }
        let time = frame.presentedTime
        let shown = time.isFinite && time > 0 && time > initialTime
        self.lock.lock()
        if self.generation != acquiredGeneration {
          self.staleCallbackCount = Self.bump(self.staleCallbackCount)
        } else if shown {
          self.presented = true
          self.presentedCallbackCount = Self.bump(self.presentedCallbackCount)
        } else {
          self.droppedCallbackCount = Self.bump(self.droppedCallbackCount)
        }
        self.lock.unlock()
      }
    }
    return drawable
  }
}

/// The `media_kit_hdr/surface-view` platform view on iOS. Backed directly by a
/// `CAMetalLayer` whose pointer is passed as mpv's `wid` so MoltenVK /
/// libplacebo renders straight into this view.
final class MpvHostView: UIView {
  override class var layerClass: AnyClass { VideoMetalLayer.self }

  var hasPresentedFrame: Bool {
    window != nil && bounds.width > 0 && bounds.height > 0
      && (layer as? VideoMetalLayer)?.hasPresentedFrame == true
  }

  var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

  /// The `mpv_handle` address whose video output lives in this view, set
  /// when `attach` arrives and cleared when a detach for it is requested.
  var attachedHandle: Int?

  /// The address mpv takes as `wid`: `metalLayer`, which MoltenVK renders into. Main only.
  var mpvWid: String {
    String(Int(bitPattern: Unmanaged.passUnretained(metalLayer).toOpaque()))
  }

  /// Called with `attachedHandle` when the view leaves its window while
  /// still attached (hot restart, an error path that skipped `detach`).
  var onLeaveWindow: ((Int) -> Void)?

  /// Called on the main thread when the host moves to another window or its
  /// scene changes screen, so the plugin can invalidate old display/frame
  /// evidence and re-query. Coalesced by the plugin.
  var onDisplayContextChanged: (() -> Void)?

  private weak var lastWindow: UIWindow?
  private weak var lastLayoutScreen: UIScreen?

  /// The EDR state `metalLayer` had when it was last committed from the
  /// main thread. Main only.
  private(set) var committedEdr: String?

  /// Number of main-thread EDR enable commits performed for this view.
  private(set) var edrCommitCount = 0

  /// Whether the layer's real pixel format and colorspace call for EDR.
  var shouldEnableEdr: Bool {
    guard let bits = Self.bitsPerComponent(metalLayer.pixelFormat), bits >= 10 else {
      return false
    }
    let name = metalLayer.colorspace?.name.map { $0 as String } ?? "none"
    return Self.isEdrColorspaceName(name)
  }

  private static func isEdrColorspaceName(_ name: String) -> Bool {
    let lowered = name.lowercased()
    if lowered.isEmpty || lowered == "none" || lowered.contains("sdr") { return false }
    if lowered.contains("2100") || lowered.contains("pq") || lowered.contains("hlg")
      || lowered.contains("extendedlinear") || lowered.contains("extended linear")
    {
      return true
    }
    return false
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    backgroundColor = .black
    metalLayer.isOpaque = true
    metalLayer.backgroundColor = UIColor.black.cgColor
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    updateDrawableSize()
    notifyIfScreenChanged()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    let windowChanged = window !== lastWindow
    lastWindow = window
    updateDrawableSize()
    if windowChanged {
      resetLayerEvidence()
      lastLayoutScreen = window?.windowScene?.screen
      onDisplayContextChanged?()
    } else {
      notifyIfScreenChanged()
    }
  }

  private func notifyIfScreenChanged() {
    let screen = window?.windowScene?.screen
    guard screen !== lastLayoutScreen else { return }
    lastLayoutScreen = screen
    updateDrawableSize()
    onDisplayContextChanged?()
  }

  func updateDrawableSize() {
    let screen = window?.windowScene?.screen
    let scale = screen?.nativeScale ?? UIScreen.main.nativeScale
    if metalLayer.contentsScale != scale {
      metalLayer.contentsScale = scale
    }
    guard bounds.width > 0, bounds.height > 0 else { return }
    let width = max(1, (bounds.width * scale).rounded())
    let height = max(1, (bounds.height * scale).rounded())
    let size = CGSize(width: width, height: height)
    if metalLayer.drawableSize != size {
      metalLayer.drawableSize = size
    }
  }

  /// Clears the cached EDR state and presented-frame evidence so the next
  /// frame and `commitEdrState()` confirm the current swapchain. Main only.
  func resetLayerEvidence() {
    disableEdrIfNeeded()
    committedEdr = nil
    (layer as? VideoMetalLayer)?.resetPresentation()
  }

  /// Kept for existing callers; the presented latch belongs to the same
  /// swapchain lifetime as the EDR commit.
  func resetCommittedEdr() {
    resetLayerEvidence()
  }

  /// Current native layer facts. A presented frame, a 10-bit-or-higher layer
  /// format, an EDR-aware colorspace and `wantsExtendedDynamicRangeContent`
  /// are reported separately so Dart never infers HDR from a single flag.
  var layerEvidence: [String: Any] {
    let metal = metalLayer
    let space = metal.colorspace?.name.map { $0 as String } ?? "none"
    let screen = window?.windowScene?.screen
    let sample = (layer as? VideoMetalLayer)?.presentationSample
    let counters = sample?.counters
    // 这里没有命令缓冲区访问权，无法观察命令提交或 GPU 完成；不伪造这两个
    // 字段，`commandSubmitted` / `gpuCompleted` 缺省即表示未知。
    var values: [String: Any] = [
      "presented": sample?.presented == true && window != nil && bounds.width > 0 && bounds.height > 0,
      "inWindow": window != nil && screen != nil && bounds.width > 0 && bounds.height > 0,
      "pixelFormat": Self.pixelFormatName(metal.pixelFormat),
      "pixelFormatRaw": Int(metal.pixelFormat.rawValue),
      "wantsExtendedDynamicRangeContent": false,
      "hasEdrMetadata": false,
      "isOpaque": metal.isOpaque,
      "colorspace": space,
      "drawableAcquiredCount": counters?.drawableAcquired ?? 0,
      "drawableNilCount": counters?.drawableNil ?? 0,
      "presentedCallbackCount": counters?.presentedCallbacks ?? 0,
      "droppedCallbackCount": counters?.droppedCallbacks ?? 0,
      "staleCallbackCount": counters?.staleCallbacks ?? 0,
      "drawableLiveCount": sample?.drawableLiveCount ?? 0,
      "positivePresentedTimeCount": sample?.positivePresentedTimeCount ?? 0,
      "presentationSource": sample?.presentationSource ?? "none",
      "layerGeneration": counters?.generation ?? 0,
      "boundsWidth": Double(bounds.width),
      "boundsHeight": Double(bounds.height),
      "drawableWidth": Double(metal.drawableSize.width),
      "drawableHeight": Double(metal.drawableSize.height),
      "contentsScale": Double(metal.contentsScale),
      "edrCommitCount": edrCommitCount,
    ]
    if let bits = Self.bitsPerComponent(metal.pixelFormat) {
      values["bitsPerComponent"] = bits
    }
    if #available(iOS 16.0, *) {
      values["wantsExtendedDynamicRangeContent"] = metal.wantsExtendedDynamicRangeContent
      values["hasEdrMetadata"] = metal.edrMetadata != nil
      if let screen {
        values["edrHeadroom"] = Double(screen.currentEDRHeadroom)
        values["potentialHeadroom"] = Double(screen.potentialEDRHeadroom)
      }
    }
    return values
  }

  private static func pixelFormatName(_ format: MTLPixelFormat) -> String {
    switch format {
    case .rgba8Unorm: return "rgba8Unorm"
    case .rgba8Unorm_srgb: return "rgba8Unorm_srgb"
    case .bgra8Unorm: return "bgra8Unorm"
    case .bgra8Unorm_srgb: return "bgra8Unorm_srgb"
    case .rgb10a2Unorm: return "rgb10a2Unorm"
    case .bgr10a2Unorm: return "bgr10a2Unorm"
    case .bgra10_xr: return "bgra10_xr"
    case .bgra10_xr_srgb: return "bgra10_xr_srgb"
    case .bgr10_xr: return "bgr10_xr"
    case .bgr10_xr_srgb: return "bgr10_xr_srgb"
    case .rgba16Float: return "rgba16Float"
    default: return "unknown"
    }
  }

  private static func bitsPerComponent(_ format: MTLPixelFormat) -> Int? {
    switch format {
    case .rgba8Unorm, .rgba8Unorm_srgb, .bgra8Unorm, .bgra8Unorm_srgb:
      return 8
    case .rgb10a2Unorm, .bgr10a2Unorm, .bgra10_xr, .bgra10_xr_srgb,
      .bgr10_xr, .bgr10_xr_srgb:
      return 10
    case .rgba16Float:
      return 16
    default:
      return nil
    }
  }

  /// Re-commits, from the main thread, the EDR flag of `metalLayer` to match
  /// the layer's current format and colorspace. Main only.
  ///
  /// MoltenVK's iOS build never sets `wantsExtendedDynamicRangeContent` even
  /// after it configures a 10-bit layer with an HDR colorspace, so the main
  /// thread enables it explicitly once the view is attached and in a window.
  /// Turning it off when the layer falls back to SDR or leaves the window
  /// keeps Core Animation from holding stale EDR state.
  func commitEdrState() {
    guard Thread.isMainThread else { return }
    guard #available(iOS 16.0, *) else { return }
    if attachedHandle != nil && window != nil && shouldEnableEdr {
      enableEdrIfNeeded()
    } else {
      disableEdrIfNeeded()
    }
  }

  @available(iOS 16.0, *)
  private func enableEdrIfNeeded() {
    let state = Self.edrState(of: metalLayer)
    let alreadyWanted = metalLayer.wantsExtendedDynamicRangeContent
    if alreadyWanted && committedEdr == state { return }
    CATransaction.begin()
    if alreadyWanted {
      metalLayer.wantsExtendedDynamicRangeContent = false
      CATransaction.commit()
      CATransaction.begin()
    }
    metalLayer.wantsExtendedDynamicRangeContent = true
    CATransaction.commit()
    committedEdr = Self.edrState(of: metalLayer)
    edrCommitCount = min(edrCommitCount + 1, Int.max - 1)
  }

  /// Turns off EDR when it is currently on, inside a transaction. Main only.
  func disableEdrIfNeeded() {
    guard Thread.isMainThread else { return }
    guard #available(iOS 16.0, *) else { return }
    guard metalLayer.wantsExtendedDynamicRangeContent else {
      committedEdr = nil
      return
    }
    CATransaction.begin()
    metalLayer.wantsExtendedDynamicRangeContent = false
    CATransaction.commit()
    committedEdr = nil
  }

  @available(iOS 16.0, *)
  private static func edrState(of metal: CAMetalLayer) -> String {
    let space = metal.colorspace?.name.map { $0 as String } ?? "none"
    let metadata = metal.edrMetadata.map { "\(ObjectIdentifier($0).hashValue)" } ?? "none"
    return "\(metal.wantsExtendedDynamicRangeContent) \(space) \(metadata)"
  }

  override func willMove(toWindow newWindow: UIWindow?) {
    super.willMove(toWindow: newWindow)
    if newWindow == nil {
      resetLayerEvidence()
    }
    guard newWindow == nil, let handle = attachedHandle else { return }
    attachedHandle = nil
    onLeaveWindow?(handle)
  }
}

/// Thin `FlutterPlatformView` wrapper returning `MpvHostView` from `view()`.
final class MpvPlatformView: NSObject, FlutterPlatformView {
  private let hostView: MpvHostView

  init(hostView: MpvHostView) {
    self.hostView = hostView
    super.init()
  }

  func view() -> UIView {
    hostView
  }
}
#endif
