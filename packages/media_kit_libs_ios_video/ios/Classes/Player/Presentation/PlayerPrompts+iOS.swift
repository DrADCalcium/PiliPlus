#if os(iOS)
import UIKit

private final class PlayerPromptButton: UIButton {
  var key = ""
  private let ink = PlayerInk()
  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    guard super.beginTracking(touch, with: event) else { return false }
    ink.begin(in: self, at: touch.location(in: self))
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

  func slide(enter: Bool) {
    let x = -bounds.width
    let offset = layer.presentation()?.transform.m41 ?? 0
    if !enter { isUserInteractionEnabled = false }
    guard window != nil, !UIAccessibility.isReduceMotionEnabled, x < 0 else {
      if !enter { removeFromSuperview() }
      return
    }
    CATransaction.begin()
    if !enter {
      CATransaction.setCompletionBlock { [weak self] in self?.removeFromSuperview() }
    }
    let animation = CABasicAnimation(keyPath: "transform.translation.x")
    animation.fromValue = enter ? x : offset
    animation.toValue = enter ? 0 : x
    animation.duration = 0.3 * (enter ? 1 : max(0, 1 - Double(offset / x)))
    animation.timingFunction = .init(name: .linear)
    animation.isRemovedOnCompletion = enter
    animation.fillMode = .both
    layer.add(animation, forKey: "prompt")
    CATransaction.commit()
  }
}

/// The overlay is transparent to touches outside the actual prompts.
final class PlayerPrompts: UIView {
  private var choices = [UIButton]()
  private var skips = [PlayerPromptButton]()
  private var revision = 0
  private var full = false
  private var visible = false
  private var insets = UIEdgeInsets.zero
  private let emit: (String, PlayerMap) -> Void
  var count: Int { choices.count + skips.count }

  init(emit: @escaping (String, PlayerMap) -> Void) {
    self.emit = emit
    super.init(frame: .zero)
  }
  required init?(coder: NSCoder) { nil }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    if isHidden || count == 0 { return false }
    return subviews.contains { !$0.isHidden && $0.isUserInteractionEnabled && $0.frame.contains(point) }
  }

  func show(_ data: PlayerMap) {
    revision = data["revision"] as? Int ?? 0
    choices.forEach { $0.removeFromSuperview() }
    var previous = skips
    var appearing = [PlayerPromptButton]()
    func make(_ item: PlayerMap) -> PlayerPromptButton {
      let dismissible = item.flag("dismiss")
      let key = (item["identity"] as? NSNumber)?.stringValue ?? item.string("label")
      let button: PlayerPromptButton
      let reused: Bool
      if dismissible, let old = previous.firstIndex(where: { $0.key == key }) {
        button = previous.remove(at: old)
        button.cancelTracking(with: nil)
        reused = true
      } else {
        button = PlayerPromptButton(type: .custom)
        button.key = key
        if dismissible { appearing.append(button) }
        reused = false
      }
      button.isEnabled = true
      button.backgroundColor = data.color("background", .secondarySystemBackground)
      button.layer.cornerRadius = 6
      button.tag = item["index"] as? Int ?? -1
      button.setTitle(item.string("label"), for: .normal)
      button.setTitleColor(data.color("foreground", .label), for: .normal)
      button.titleLabel?.numberOfLines = 0
      button.titleLabel?.textAlignment = dismissible ? .left : .center
      button.titleLabel?.font = .systemFont(ofSize: CGFloat(data.value("font",14)),
                                            weight: dismissible ? .regular : .medium)
      button.contentEdgeInsets = dismissible ? UIEdgeInsets(top: 4,left: 8,bottom: 4,right: 8)
                                            : UIEdgeInsets(top: 10,left: 15,bottom: 10,right: 15)
      if reused { return button }
      button.addTarget(self, action: #selector(tap(_:)), for: .touchUpInside)
      if dismissible {
        let swipe = UIPanGestureRecognizer(target: self, action: #selector(dismiss(_:)))
        swipe.maximumNumberOfTouches = 1
        button.addGestureRecognizer(swipe)
      }
      addSubview(button)
      return button
    }
    skips = (data["skips"] as? [PlayerMap] ?? []).map(make)
    choices = (data["choices"] as? [PlayerMap] ?? []).map(make)
    for button in previous { button.slide(enter: false) }
    setNeedsLayout()
    layoutIfNeeded()
    for button in appearing { button.slide(enter: true) }
  }

  func setControls(visible: Bool, locked: Bool, full: Bool, insets: UIEdgeInsets) {
    isHidden = locked
    if self.visible == visible && self.full == full && self.insets == insets { return }
    self.visible = visible
    self.full = full
    self.insets = insets
    setNeedsLayout()
  }

  private func act(_ sender: UIButton, dismiss: Bool) {
    guard sender.superview === self, !isHidden, sender.isEnabled else { return }
    if choices.contains(sender) { choices.forEach { $0.isEnabled = false } }
    sender.isEnabled = false
    emit("prompt",["revision":revision,"index":sender.tag,"dismiss":dismiss])
  }

  @objc private func tap(_ button: UIButton) { act(button,dismiss: false) }
  @objc private func dismiss(_ sender: UIPanGestureRecognizer) {
    let direction = sender.translation(in: self)
    guard direction.x < 0, abs(direction.x) > abs(direction.y) else { return }
    if let button = sender.view as? UIButton { act(button,dismiss: true) }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard count > 0 else { return }
    // The page places both stacks in the player's coordinates. Only the
    // toolbar itself has the extra horizontal safe area inset.
    let safe = bounds
    let width = max(1, safe.width - 32)
    let left = safe.minX + 16
    var y = safe.maxY - (full ? max(75,safe.height * 0.25) : 75)
    for chip in skips {
      let w = min(width, 120 * (chip.titleLabel?.font.pointSize ?? 14) / 14)
      let size = chip.sizeThatFits(CGSize(width: w,height: 500))
      y -= size.height
      chip.frame = CGRect(x: left,y: y,width: min(w,size.width),height: size.height)
      y -= 5
    }
    let end = safe.maxY - (visible ? 75 : 16)
    var rows = [[UIButton]]()
    var x: CGFloat = 0
    for button in choices {
      var size = button.sizeThatFits(CGSize(width: width, height: 500))
      size.width = min(width, size.width)
      if rows.isEmpty || x + size.width > width {
        rows.append([])
        x = 0
      }
      rows[rows.count - 1].append(button)
      button.frame = CGRect(origin: CGPoint(x: x, y: 0),size: size)
      x += size.width + 25
    }
    y = end
    for row in rows.reversed() {
      let start = left + max(0, (width - (row.last?.frame.maxX ?? width)) / 2)
      let h = row.map { $0.bounds.height }.max() ?? 0
      y -= h
      for button in row {
        button.frame.origin.x += start
        button.frame.origin.y = y + (h - button.bounds.height) / 2
      }
      y -= 10
    }
  }
}
#endif
