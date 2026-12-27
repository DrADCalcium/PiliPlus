#if os(iOS)
import UIKit

/// SliderTheme used by HeaderMixin and HeaderControl. The control receives
/// the whole 44 pt padded band. Only its centre 12 pt contain the thumb.
final class PlayerSettingSlider: UIControl {
  private let scale: PlayerSliderScale
  private let rail = UIView()
  private let fill = UIView()
  private let knob = UIView()
  private let halo = UIView()
  private let thumb = UIView()
  private let bubble = UIView()
  private let pointer = CAShapeLayer()
  private let reading = UILabel()
  private let activeDot: UIColor
  private let inactiveDot: UIColor
  private var dots = [CALayer]()
  private var dismissWork: DispatchWorkItem?
  private var hideAfter: CFTimeInterval = 0
  private(set) var value: Double
  var changed: ((Double, Bool) -> Void)?

  init(_ row: PlayerMap, accent: UIColor, theme: PlayerMap) {
    let scale = PlayerSliderScale(minimum: row.value("min"), maximum: row.value("max", 1),
                                  step: row.value("step"), discrete: row["discrete"] as? Bool != false)
    self.scale = scale
    value = scale.snapped(row.value("value"))
    let contrast = theme.color("onPrimary", .white)
    activeDot = contrast.withAlphaComponent(0.38)
    inactiveDot = theme.color("variant", .secondaryLabel).withAlphaComponent(0.38)
    super.init(frame: .zero)
    tintColor = accent
    isAccessibilityElement = true
    accessibilityTraits = .adjustable
    accessibilityLabel = row.string("label")
    for item in [rail, fill, knob] {
      item.isUserInteractionEnabled = false
      addSubview(item)
    }
    rail.backgroundColor = theme.color("inactive", .systemGray5)
    rail.layer.cornerRadius = 1.5
    fill.backgroundColor = accent
    fill.layer.cornerRadius = 2.5
    for item in [halo, thumb, bubble] { knob.addSubview(item) }
    halo.frame = CGRect(x: -24, y: -24, width: 48, height: 48)
    halo.backgroundColor = accent.withAlphaComponent(0.10)
    halo.layer.cornerRadius = 24
    thumb.frame = CGRect(x: -6, y: -6, width: 12, height: 12)
    thumb.layer.cornerRadius = 6
    thumb.backgroundColor = accent
    thumb.layer.shadowOpacity = 0.28
    thumb.layer.shadowOffset = CGSize(width: 0, height: 1)
    thumb.layer.shadowRadius = 1
    bubble.layer.addSublayer(pointer)
    pointer.fillColor = accent.cgColor
    reading.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("font12", 12)))
    reading.textColor = contrast
    reading.textAlignment = .center
    bubble.addSubview(reading)
    halo.isHidden = true
    bubble.isHidden = true
  }
  required init?(coder: NSCoder) { nil }

  func describe(_ title: String, indicator: String) {
    accessibilityValue = title
    reading.text = indicator
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let x = w * scale.fraction(value)
    rail.frame = CGRect(x: 0, y: bounds.midY - 1.5, width: w, height: 3)
    fill.frame = CGRect(x: 0, y: bounds.midY - 2.5, width: x, height: 5)
    knob.center = CGPoint(x: x, y: bounds.midY)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let count = scale.tickCount(width: w)
    if count != dots.count {
      dots.forEach { $0.removeFromSuperlayer() }
      dots = (0..<count).map { _ in
        let dot = CALayer()
        dot.cornerRadius = 2.5
        dot.bounds.size = CGSize(width: 5, height: 5)
        layer.insertSublayer(dot, below: knob.layer)
        return dot
      }
    }
    for (index, dot) in dots.enumerated() {
      let cx = 1.5 + (w - 3) * CGFloat(index) / CGFloat(count - 1)
      dot.position = CGPoint(x: cx, y: bounds.midY)
      dot.backgroundColor = (cx <= x ? activeDot : inactiveDot).cgColor
    }
    if scale.discrete && !bubble.isHidden {
      // Material's drop scales about its tip, 16 points above the thumb.
      bubble.center = CGPoint(x: 0, y: -16)
      let width = max(20, ceil(reading.intrinsicContentSize.width)) + 8
      var dx: CGFloat = 0
      if let window {
        let screenX = convert(CGPoint(x: x, y: 0), to: window).x
        let margin = 8 + width / 2
        dx = max(margin, min(window.bounds.width - margin, screenX)) - screenX
      }
      reading.frame = CGRect(x: dx - width / 2, y: -34, width: width, height: 28)
      let path = UIBezierPath()
      path.move(to: .zero)
      path.addLine(to: CGPoint(x: -10, y: -10))
      path.addLine(to: CGPoint(x: 10, y: -10))
      path.close()
      path.append(UIBezierPath(roundedRect: reading.frame, cornerRadius: 4))
      pointer.path = path.cgPath
    }
    CATransaction.commit()
  }

  private func reveal(_ view: UIView, _ visible: Bool) {
    let from = view.isHidden ? CGFloat(0) : (view.layer.presentation()?.transform.m11 ?? 1)
    view.layer.removeAnimation(forKey: "reaction")
    view.isHidden = false
    let target: CGFloat = visible ? 1 : 0
    view.transform = CGAffineTransform(scaleX: target, y: target)
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let motion = CABasicAnimation(keyPath: "transform.scale")
    motion.fromValue = from
    motion.toValue = target
    motion.duration = 0.1
    motion.timingFunction = visible ? .init(controlPoints: 0.4, 0, 0.2, 1) :
                                      .init(controlPoints: 0.8, 0, 0.6, 1)
    view.layer.add(motion, forKey: "reaction")
  }

  private func pressed(_ down: Bool) {
    dismissWork?.cancel()
    reveal(halo, down)
    guard scale.discrete else { return }
    if down {
      hideAfter = CACurrentMediaTime() + 0.5
      reveal(bubble, true)
      setNeedsLayout()
    } else {
      let hide = DispatchWorkItem { [weak self] in
        guard let self else { return }
        self.reveal(self.bubble, false)
      }
      dismissWork = hide
      DispatchQueue.main.asyncAfter(deadline: .now() + max(0, hideAfter - CACurrentMediaTime()), execute: hide)
    }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil {
      dismissWork?.cancel()
      for view in [halo, bubble] {
        view.layer.removeAnimation(forKey: "reaction")
        view.isHidden = true
      }
    }
  }

  func setValue(_ next: Double, ended: Bool) {
    let snapped = scale.snapped(next)
    guard value != snapped || ended else { return }
    value = snapped
    changed?(value, ended)
    setNeedsLayout()
    if scale.discrete && !UIAccessibility.isReduceMotionEnabled {
      UIView.animate(withDuration: 0.075, delay: 0,
                     options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]) {
        self.layoutIfNeeded()
      }
    }
  }

  private func track(_ touch: UITouch) {
    let fraction = Double(touch.location(in: self).x / max(1, bounds.width))
    setValue(scale.minimum + fraction * (scale.maximum - scale.minimum), ended: false)
  }

  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    guard isEnabled else { return false }
    pressed(true)
    track(touch)
    return true
  }
  override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    track(touch)
    return true
  }
  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    pressed(false)
    changed?(value, true)
  }
  override func cancelTracking(with event: UIEvent?) {
    pressed(false)
    changed?(value, true)
  }
  override func accessibilityIncrement() { setValue(value + scale.step, ended: true) }
  override func accessibilityDecrement() { setValue(value - scale.step, ended: true) }

  #if targetEnvironment(simulator)
  func indicatorSample() -> PlayerMap {
    pressed(true)
    layoutIfNeeded()
    let sample: PlayerMap = ["text": reading.text ?? "", "hidden": bubble.isHidden,
                             "ticks": dots.count, "diameter": Double(halo.bounds.width),
                             "track": Double(rail.bounds.height), "fill": Double(fill.bounds.height)]
    pressed(false)
    return sample
  }
  #endif
}
#endif
