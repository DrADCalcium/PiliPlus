#if os(iOS)
import AVFoundation
import Flutter
import UIKit

/// Only wraps player surfaces which explicitly request native geometry.
/// Old host views retain their old layout and layer ownership.
final class VideoViewport: UIView {
  private static let active = NSMapTable<NSNumber, VideoViewport>.strongToWeakObjects()
  private let content: UIView
  private let key: NSNumber
  private var startup: PlayerStartupMask?
  private(set) var geometry = VideoGeometry()
  private var videoSize: CGSize = .zero
  var zoomChanged: ((Bool) -> Void)?

  static func find(_ id: Int) -> VideoViewport? { active.object(forKey: NSNumber(value: id)) }

  static func wrap(_ view: UIView, args: Any?) -> UIView {
    guard let id = (args as? [String: Any])?["viewport"] as? NSNumber, id.intValue > 0 else { return view }
    let viewport = VideoViewport(key: id, content: view)
    if let mask = (args as? [String: Any])?["startup"] as? PlayerMap {
      viewport.showStartup(mask)
    }
    return viewport
  }

  static func register(_ messenger: FlutterBinaryMessenger) -> FlutterMethodChannel {
    let channel = FlutterMethodChannel(name: "piliplus/viewport", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard let args = call.arguments as? [String: Any],
            let id = args["viewport"] as? Int, let current = find(id) else { return result(false) }
      switch call.method {
      case "configure":
        if let raw = args["fit"] as? String, let fit = VideoGeometry.Fit(rawValue: raw) {
          current.geometry.fit = fit
        }
        current.geometry.quarterTurns = ((args["angle"] as? Int ?? 0) / 90) % 4
        current.geometry.flipX = args["flipX"] as? Bool == true
        current.geometry.flipY = args["flipY"] as? Bool == true
        current.geometry.shrink = args["shrink"] as? Bool == true
        current.geometry.align = CGPoint(x: args["x"] as? Double ?? 0, y: args["y"] as? Double ?? 0)
        current.setNeedsLayout()
      case "startup": current.showStartup(args)
      case "isMasked": return result(current.startup != nil)
      case "reset": current.reset()
      case "pinch":
        guard let factor = args["factor"] as? Double else { return result(false) }
        current.pinch(CGFloat(factor),
          from: CGPoint(x: args["px"] as? Double ?? 0, y: args["py"] as? Double ?? 0),
          to: CGPoint(x: args["x"] as? Double ?? 0, y: args["y"] as? Double ?? 0))
      default: return result(FlutterMethodNotImplemented)
      }
      result(current.adjusted)
    }
    return channel
  }

  private init(key: NSNumber, content: UIView) {
    self.content = content
    self.key = key
    super.init(frame: content.frame)
    if let former = Self.active.object(forKey: key) {
      geometry = former.geometry
      videoSize = former.videoSize
    }
    clipsToBounds = true
    backgroundColor = .black
    isUserInteractionEnabled = false
    addSubview(content)
    Self.active.setObject(self, forKey: key)
  }

  required init?(coder: NSCoder) { nil }

  private func showStartup(_ args: PlayerMap) {
    guard args.flag("visible") else {
      startup?.removeFromSuperview()
      startup = nil
      return
    }
    if startup == nil {
      let mask = PlayerStartupMask()
      mask.frame = bounds
      addSubview(mask)
      startup = mask
    }
    startup?.update(args)
  }

  func setVideoSize(_ size: CGSize) {
    guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite,
          videoSize != size else { return }
    videoSize = size
    setNeedsLayout()
  }

  var adjusted: Bool { abs(geometry.zoom - 1) > 0.0001 || geometry.offset != .zero }

  private func stopRestore(resumeFromPresentation: Bool) {
    let layer = content.layer
    guard layer.animation(forKey: "restore") != nil else { return }
    if resumeFromPresentation, let displayed = layer.presentation() {
      let model = layer.affineTransform(), current = displayed.affineTransform()
      let length = hypot(model.a, model.b)
      if length > 0 {
        geometry.zoom = hypot(current.a, current.b) / length
        geometry.offset = CGPoint(x: displayed.position.x - layer.position.x,
                                  y: displayed.position.y - layer.position.y)
        geometry.normalize()
      }
    }
    layer.removeAnimation(forKey: "restore")
  }

  func reset(animated: Bool = false) {
    layoutIfNeeded()
    let layer = content.layer
    let shown = layer.presentation() ?? layer
    let position = shown.position
    let transform = shown.transform
    let animate = animated && adjusted && window != nil && !UIAccessibility.isReduceMotionEnabled
    stopRestore(resumeFromPresentation: false)
    geometry.reset()
    setNeedsLayout()
    layoutIfNeeded()
    zoomChanged?(false)
    guard animate else { return }
    // Matrix4Tween affects only the picture. Keep drawable dimensions,
    // captions, danmaku and the HUD untouched during the 255 ms return.
    let move = CABasicAnimation(keyPath: "position")
    move.fromValue = NSValue(cgPoint: position)
    move.toValue = NSValue(cgPoint: layer.position)
    let scale = CABasicAnimation(keyPath: "transform")
    scale.fromValue = NSValue(caTransform3D: transform)
    scale.toValue = NSValue(caTransform3D: layer.transform)
    move.duration = PlayerMotion.restore
    scale.duration = PlayerMotion.restore
    let group = CAAnimationGroup()
    group.animations = [move, scale]
    group.duration = PlayerMotion.restore
    group.timingFunction = .init(controlPoints: 0, 0, 0.58, 1)
    layer.add(group, forKey: "restore")
  }

  func pinch(_ factor: CGFloat, from previous: CGPoint, to current: CGPoint) {
    let before = adjusted
    stopRestore(resumeFromPresentation: true)
    geometry.pinch(factor: factor, previous: previous, current: current)
    setNeedsLayout()
    if adjusted != before { zoomChanged?(adjusted) }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.width > 0, bounds.height > 0 else { return }
    startup?.frame = bounds
    if geometry.viewport != bounds.size || geometry.source != videoSize {
      stopRestore(resumeFromPresentation: false)
    }
    geometry.viewport = bounds.size
    geometry.source = videoSize
    geometry.normalize()
    let rect = geometry.frame
    let targetWidth = geometry.swapped ? rect.height : rect.width
    let targetHeight = geometry.swapped ? rect.width : rect.height
    // Bound the drawable size to the visible display. Pinching or animating
    // the controls must not allocate a new Metal swapchain on every move.
    let size = geometry.swapped
      ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
    let transform = CGAffineTransform(scaleX: geometry.flipX ? -1 : 1, y: geometry.flipY ? -1 : 1)
      .rotated(by: CGFloat(geometry.quarterTurns) * .pi / 2)
      .scaledBy(x: targetWidth / size.width, y: targetHeight / size.height)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if content.transform != transform || content.center != CGPoint(x: rect.midX, y: rect.midY) {
      stopRestore(resumeFromPresentation: false)
    }
    content.bounds = CGRect(origin: .zero, size: size)
    content.center = CGPoint(x: rect.midX, y: rect.midY)
    content.transform = transform
    CATransaction.commit()
  }
}
#endif
