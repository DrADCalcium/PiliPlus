#if os(iOS)
import UIKit

final class PlayerOptionChip: UIButton {
  private let ink = PlayerInk()

  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    guard super.beginTracking(touch, with: event) else { return false }
    ink.begin(in: self, at: touch.location(in: self), radius: bounds.midY,
              color: tintColor.withAlphaComponent(0.12))
    return true
  }

  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    ink.end()
    super.endTracking(touch, with: event)
  }

  override func cancelTracking(with event: UIEvent?) {
    ink.end()
    super.cancelTracking(with: event)
  }
}

/// Material 3 Switch with the app's selected checkmark. Layer animations
/// interpolate between the last presented values on quick reversals.
final class PlayerToggle: UIControl {
  private let track = UIView()
  private let carrier = UIView()
  private let thumb = UIView()
  private let check = UILabel()
  private let theme: PlayerMap
  private let accent: UIColor
  private let scale: CGFloat
  private var startX: CGFloat?
  private var dragging = false
  private(set) var isOn: Bool

  init(on: Bool, accent: UIColor, theme: PlayerMap, scale: CGFloat) {
    self.isOn = on
    self.accent = accent
    self.theme = theme
    self.scale = scale
    super.init(frame: CGRect(x: 0, y: 0, width: 52 * scale, height: 32 * scale))
    isAccessibilityElement = true
    for view in [track, carrier, thumb, check] { view.isUserInteractionEnabled = false }
    addSubview(track)
    track.frame = bounds
    track.layer.cornerRadius = 16 * scale
    track.addSubview(carrier)
    carrier.addSubview(thumb)
    check.textAlignment = .center
    check.textColor = theme.color("onPrimaryContainer", accent)
    var glyph = theme["done"] as? PlayerMap ?? [:]
    glyph["size"] = 16 * scale
    if !PlayerIcons.apply(glyph, to: check) { check.text = "✓" }
    check.frame = CGRect(x: -10 * scale, y: -10 * scale, width: 20 * scale, height: 20 * scale)
    carrier.addSubview(check)
    render(on ? 1 : 0, animated: false)
  }

  required init?(coder: NSCoder) { nil }

  private func render(_ amount: CGFloat, animated: Bool, pressed: Bool = false) {
    let on = amount >= 0.5
    let outlined = theme.color("outline", .systemGray)
    let d: CGFloat = (pressed ? 28 : on ? 24 : 16) * scale
    let p = carrier.layer.presentation() ?? carrier.layer
    let start = p.position
    let before = thumb.layer.presentation() ?? thumb.layer
    let size = before.bounds.size
    let center = CGPoint(x: (16 + 20 * amount) * scale, y: 16 * scale)
    let duration = animated && !UIAccessibility.isReduceMotionEnabled ? 0.30 : 0
    carrier.layer.removeAnimation(forKey: "position")
    thumb.layer.removeAnimation(forKey: "size")
    thumb.layer.removeAnimation(forKey: "radius")
    carrier.center = center
    thumb.bounds.size = CGSize(width: d, height: d)
    thumb.layer.cornerRadius = d / 2
    track.layer.borderWidth = 2 * scale
    track.layer.borderColor = (on ? UIColor.clear : outlined).cgColor
    accessibilityTraits = on ? [.button, .selected] : .button
    accessibilityValue = on ? "开" : "关"
    let colors = {
      self.track.backgroundColor = on ? self.accent : self.theme.color("track", .systemGray5)
      self.thumb.backgroundColor = on ? self.theme.color("onPrimary", .white) : outlined
      self.check.alpha = on ? 1 : 0
    }
    guard duration > 0 else { colors(); return }
    UIView.animate(withDuration: duration, delay: 0,
                   options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut], animations: colors)
    let move = CABasicAnimation(keyPath: "position")
    move.fromValue = NSValue(cgPoint: start)
    move.toValue = NSValue(cgPoint: center)
    move.timingFunction = .init(controlPoints: 0.175, 0.885, 0.32, 1.275)
    move.duration = duration
    carrier.layer.add(move, forKey: "position")
    let sizes = [size, CGSize(width: 34 * scale, height: 22 * scale), thumb.bounds.size, thumb.bounds.size]
    for (key, path) in [("size", "bounds.size"), ("radius", "cornerRadius")] {
      let change = CAKeyframeAnimation(keyPath: path)
      if key == "size" { change.values = sizes.map { NSValue(cgSize: $0) } }
      else { change.values = sizes.map { NSNumber(value: Double($0.height / 2)) } }
      change.duration = duration
      change.keyTimes = [0, 0.11, 0.83, 1]
      change.timingFunctions = [.init(controlPoints: 0.31, 0, 0.56, 1),
                                .init(controlPoints: 0.2, 0, 0, 1), .init(name: .linear)]
      thumb.layer.add(change, forKey: key)
    }
  }

  func toggle() {
    guard isEnabled else { return }
    isOn.toggle()
    render(isOn ? 1 : 0, animated: true)
    sendActions(for: .valueChanged)
  }

  override func accessibilityActivate() -> Bool { toggle(); return true }

  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    guard isEnabled else { return false }
    startX = touch.location(in: self).x
    dragging = false
    render(isOn ? 1 : 0, animated: false, pressed: true)
    return true
  }

  override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    guard let startX else { return false }
    let x = touch.location(in: self).x
    dragging = dragging || abs(x - startX) > 4
    if dragging { render(min(1, max(0, (x / scale - 16) / 20)), animated: false, pressed: true) }
    return true
  }

  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    let point = touch?.location(in: self)
    startX = nil
    if let point, dragging ? (point.x >= bounds.midX) != isOn : bounds.contains(point) { toggle() }
    else { render(isOn ? 1 : 0, animated: false) }
  }

  override func cancelTracking(with event: UIEvent?) {
    startX = nil
    render(isOn ? 1 : 0, animated: false)
  }
}
#endif
