#if os(iOS)
import UIKit

/// Match AnimatedIcon's path interpolation without driving a display link
/// or asking Dart to send individual frames.
final class PlayerPlayGlyph: UIView {
  private let shapes = PlayerPlayPause.paths.map { _ in CAShapeLayer() }
  private(set) var motion: PlayerTransition?

  init() {
    super.init(frame: CGRect(x: 0, y: 0, width: 20, height: 20))
    isUserInteractionEnabled = false
    for shape in shapes {
      shape.frame = bounds
      shape.fillColor = UIColor.white.cgColor
      layer.addSublayer(shape)
    }
  }
  required init?(coder: NSCoder) { nil }

  static func path(_ track: PlayerIconTrack, _ points: [Double]) -> CGPath {
    func point(_ n: Int) -> CGPoint {
      let i = track.indices[n]
      let scale = 20 / PlayerPlayPause.canvas
      return CGPoint(x: points[i] * scale, y: points[i + 1] * scale)
    }
    let path = CGMutablePath()
    path.move(to: point(0))
    for i in stride(from: 1, through: 10, by: 3) {
      path.addCurve(to: point(i + 2), control1: point(i), control2: point(i + 1))
    }
    path.closeSubpath()
    return path
  }

  #if targetEnvironment(simulator)
  /// Only the simulator test host requests this contact sheet. Render the
  /// actual CAShapeLayer paths at the same scale as Flutter's reference.
  static func referenceFrames() -> Data {
    let glyph = PlayerPlayGlyph()
    let format = UIGraphicsImageRendererFormat()
    format.scale = 4
    format.opaque = false
    let count = PlayerPlayPause.frameCount
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: CGFloat(count) * 20, height: 20), format: format)
    return renderer.pngData { context in
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      for index in 0..<count {
        let t = Double(index) / Double(count - 1)
        for (shape, track) in zip(glyph.shapes, PlayerPlayPause.paths) {
          let sample = track.sample(t)
          shape.path = path(track, sample.points)
          shape.opacity = Float(sample.opacity)
        }
        glyph.layer.render(in: context.cgContext)
        context.cgContext.translateBy(x: 20, y: 0)
      }
      CATransaction.commit()
    }
  }
  #endif

  func setPlaying(_ playing: Bool, animated: Bool) {
    let target = playing ? 1.0 : 0.0
    guard motion?.to != target else { return }
    let now = layer.convertTime(CACurrentMediaTime(), from: nil)
    let from = animated && !UIAccessibility.isReduceMotionEnabled ? motion?.progress(at: now) ?? target : target
    let transition = PlayerTransition(from: from, to: target, now: now, fullDuration: PlayerMotion.playPause)
    motion = transition
    let frames = transition.iconFrames
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (shape, track) in zip(shapes, PlayerPlayPause.paths) {
      let samples = frames.map(track.sample)
      let paths = samples.map { Self.path(track, $0.points) }
      shape.removeAnimation(forKey: "playPause")
      shape.path = paths.last
      shape.opacity = Float(samples.last?.opacity ?? 1)
      guard transition.duration > 0 else { continue }
      let times = frames.map { NSNumber(value: ($0 - from) / (target - from)) }
      let path = CAKeyframeAnimation(keyPath: "path")
      path.keyTimes = times
      path.values = paths
      path.duration = transition.duration
      let opacity = CAKeyframeAnimation(keyPath: "opacity")
      opacity.keyTimes = times
      opacity.values = samples.map { NSNumber(value: $0.opacity) }
      opacity.duration = transition.duration
      let group = CAAnimationGroup()
      group.beginTime = now
      group.duration = transition.duration
      group.animations = [path, opacity]
      group.timingFunction = .init(name: .linear)
      shape.add(group, forKey: "playPause")
    }
    CATransaction.commit()
  }
}

/// The ink is clipped separately so a control's hint can extend past its edge.
final class PlayerInk: CALayer {
  private var wave: CAShapeLayer?

  func begin(in view: UIView, at point: CGPoint, radius: CGFloat = 6,
             color: UIColor = UIColor.white.withAlphaComponent(0.16)) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    frame = view.bounds
    cornerRadius = radius
    masksToBounds = true
    if superlayer == nil { view.layer.insertSublayer(self, at: 0) }
    wave?.removeFromSuperlayer()
    let splash = CAShapeLayer()
    let r = hypot(max(point.x, bounds.width - point.x), max(point.y, bounds.height - point.y))
    splash.position = point
    splash.path = UIBezierPath(ovalIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)).cgPath
    splash.fillColor = color.cgColor
    addSublayer(splash)
    wave = splash
    if !UIAccessibility.isReduceMotionEnabled {
      let grow = CABasicAnimation(keyPath: "transform.scale")
      grow.fromValue = 0.05
      grow.toValue = 1
      grow.duration = 0.225
      grow.timingFunction = .init(controlPoints: 0, 0, 0.2, 1)
      splash.add(grow, forKey: "grow")
    }
    CATransaction.commit()
  }

  func end() {
    guard let splash = wave else { return }
    wave = nil
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    CATransaction.setCompletionBlock { [weak splash] in splash?.removeFromSuperlayer() }
    splash.opacity = 0
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 1
    fade.toValue = 0
    fade.duration = 0.15
    splash.add(fade, forKey: "release")
    CATransaction.commit()
  }
}
#endif
