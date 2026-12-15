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
  // Incremented whenever the layer is rebound or leaves the foreground so a
  // late presented callback from the old swapchain cannot confirm a new one.
  private var generation = 0
  // 脱敏诊断计数，受 `lock` 保护，`resetPresentation()` 时归零。
  private var drawableAcquiredCount = 0
  private var drawableNilCount = 0
  private var presentedCallbackCount = 0
  private var droppedCallbackCount = 0

  private static let maxCount = Int.max - 1

  private static func bump(_ value: Int) -> Int {
    value < maxCount ? value + 1 : maxCount
  }

  struct Counters {
    var drawableAcquired: Int
    var drawableNil: Int
    var presentedCallbacks: Int
    var droppedCallbacks: Int
    var generation: Int
  }

  var hasPresentedFrame: Bool {
    lock.lock()
    defer { lock.unlock() }
    return presented
  }

  var counters: Counters {
    lock.lock()
    defer { lock.unlock() }
    return Counters(
      drawableAcquired: drawableAcquiredCount,
      drawableNil: drawableNilCount,
      presentedCallbacks: presentedCallbackCount,
      droppedCallbacks: droppedCallbackCount,
      generation: generation)
  }

  func resetPresentation() {
    lock.lock()
    presented = false
    generation = Self.bump(generation)
    drawableAcquiredCount = 0
    drawableNilCount = 0
    presentedCallbackCount = 0
    droppedCallbackCount = 0
    lock.unlock()
  }

  override func nextDrawable() -> CAMetalDrawable? {
    guard let drawable = super.nextDrawable() else {
      lock.lock()
      drawableNilCount = Self.bump(drawableNilCount)
      lock.unlock()
      return nil
    }
    lock.lock()
    drawableAcquiredCount = Self.bump(drawableAcquiredCount)
    let alreadyPresented = presented
    let currentGeneration = generation
    lock.unlock()
    if !alreadyPresented {
      drawable.addPresentedHandler { [weak self] frame in
        guard let self else { return }
        self.lock.lock()
        if frame.presentedTime > 0 && self.generation == currentGeneration {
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
    let counters = (layer as? VideoMetalLayer)?.counters
    var values: [String: Any] = [
      "presented": hasPresentedFrame,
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
