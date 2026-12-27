#if os(iOS)
import UIKit

/// The active list stays live while swiping. A neighbour is read-only and
/// discarded on cancellation. No section is selected or fetched mid-drag.
final class PlayerTabs: NSObject, UIGestureRecognizerDelegate {
  private let strip: UIScrollView
  private let table: UITableView
  private let rank: Bool
  private let accent: UIColor
  private let normal: UIColor
  private let indicator = UIView()
  private let divider = UIView()
  private var buttons = [PlayerOptionChip]()
  private(set) var index = 0
  private var target = 0
  private var fraction: CGFloat = 0
  private var neighbour: UITableView?
  private var settling = false
  private var generation = 0
  var prepare: ((Int) -> UITableView?)?
  var commit: ((Int) -> Void)?
  var height: CGFloat { rank ? 45 : 48 }

  init(strip: UIScrollView, table: UITableView, groups: [PlayerMap],
       rank: Bool, accent: UIColor, foreground: UIColor, theme: PlayerMap) {
    self.strip = strip
    self.table = table
    self.rank = rank
    self.accent = accent
    self.normal = theme.color("variant", foreground)
    super.init()
    strip.contentInsetAdjustmentBehavior = .never
    strip.isScrollEnabled = !rank
    for (i, tab) in groups.enumerated() {
      let button = PlayerOptionChip(type: .custom)
      button.tag = i
      button.setTitle(tab.string("title"), for: .normal)
      button.titleLabel?.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("font14", 14)))
      button.titleLabel?.adjustsFontSizeToFitWidth = true
      button.tintColor = accent
      button.addTarget(self, action: #selector(pick(_:)), for: .touchUpInside)
      button.accessibilityIdentifier = "player.tab.\(i)"
      strip.addSubview(button)
      buttons.append(button)
    }
    divider.backgroundColor = theme.color("outline", normal).withAlphaComponent(rank ? 0.3 : 0.1)
    strip.addSubview(divider)
    indicator.backgroundColor = accent
    indicator.layer.cornerRadius = 3
    indicator.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    strip.addSubview(indicator)
    let pan = UIPanGestureRecognizer(target: self, action: #selector(swipe(_:)))
    pan.delegate = self
    table.addGestureRecognizer(pan)
    table.panGestureRecognizer.require(toFail: pan)
  }

  func layout(width: CGFloat, y: CGFloat) {
    if strip.bounds.width != width { reset() }
    strip.frame = CGRect(x: 0, y: y, width: width, height: height)
    var x: CGFloat = rank ? 0 : 52
    for button in buttons {
      let w = rank ? width / CGFloat(buttons.count) : ceil(button.intrinsicContentSize.width) + 32
      button.frame = CGRect(x: x, y: 0, width: w, height: height)
      x += w
    }
    strip.contentSize = CGSize(width: max(width, x + (rank ? 0 : 60)), height: height)
    divider.frame = CGRect(x: 0, y: height - 1, width: strip.contentSize.width, height: 1)
    if neighbour == nil { position(animated: false) }
  }

  func show(_ page: Int) {
    guard buttons.indices.contains(page) else { return }
    let animated = page != index && table.window != nil
    reset()
    index = page
    for (i, button) in buttons.enumerated() {
      button.setTitleColor(i == page ? accent : normal, for: .normal)
      button.accessibilityTraits = i == page ? [.button, .selected] : .button
    }
    position(animated: animated)
  }

  private func rect(_ page: Int) -> CGRect {
    let button = buttons[page]
    let width = max(24, min(button.bounds.width - 8, ceil(button.intrinsicContentSize.width)))
    return CGRect(x: button.center.x - width / 2, y: height - 3, width: width, height: 3)
  }

  private func position(animated: Bool) {
    guard strip.bounds.width > 0 else { return }
    indicator.frame = rect(index)
    let maxOffset = max(0, strip.contentSize.width - strip.bounds.width)
    let x = min(maxOffset, max(0, buttons[index].center.x - strip.bounds.width / 2))
    strip.setContentOffset(CGPoint(x: x, y: 0), animated: animated && !UIAccessibility.isReduceMotionEnabled)
  }

  @objc private func pick(_ button: UIButton) { move(to: button.tag) }

  func move(to page: Int) {
    guard buttons.indices.contains(page) else { return }
    reset()
    guard page != index else {
      position(animated: false)
      if rank { table.setContentOffset(.zero, animated: true) }
      return
    }
    if !UIAccessibility.isReduceMotionEnabled, begin(page) { settle(advance: true) }
    else { commit?(page) }
  }

  func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    guard let pan = gestureRecognizer as? UIPanGestureRecognizer, !settling else { return false }
    let speed = pan.velocity(in: table)
    return abs(speed.x) > abs(speed.y) && buttons.indices.contains(index + (speed.x < 0 ? 1 : -1))
  }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    var view = touch.view
    while let child = view, child !== table {
      if child is UICollectionView { return false }
      view = child.superview
    }
    return true
  }

  @objc private func swipe(_ pan: UIPanGestureRecognizer) {
    let host = table.superview
    switch pan.state {
    case .began:
      _ = begin(index + (pan.velocity(in: host).x < 0 ? 1 : -1))
      fallthrough
    case .changed:
      guard neighbour != nil else { return }
      let x = pan.translation(in: host).x
      render(min(1, max(0, x * (target > index ? -1 : 1) / max(1, table.bounds.width))))
    case .ended:
      let speed = pan.velocity(in: host).x * (target > index ? -1 : 1)
      settle(advance: abs(speed) > 360 ? speed > 0 : fraction >= 0.5)
    case .cancelled, .failed: settle(advance: false)
    default: break
    }
  }

  private func begin(_ page: Int) -> Bool {
    guard buttons.indices.contains(page), let box = table.superview,
          let preview = prepare?(page) else { return false }
    target = page
    neighbour = preview
    box.insertSubview(preview, aboveSubview: table)
    render(0)
    return true
  }

  private func render(_ value: CGFloat) {
    fraction = value
    let span = table.bounds.width * (target > index ? 1 : -1)
    table.transform = CGAffineTransform(translationX: -span * value, y: 0)
    neighbour?.transform = CGAffineTransform(translationX: span * (1 - value), y: 0)
    indicator.frame = PlayerMotion.tabIndicator(rect(index), rect(target), value)
  }

  private func settle(advance: Bool) {
    guard let preview = neighbour, !settling else { return }
    let token = generation
    settling = true
    let from = fraction
    let to: CGFloat = advance ? 1 : 0
    let duration = UIAccessibility.isReduceMotionEnabled ? 0 : PlayerMotion.tab * Double(abs(to - from))
    let origin = rect(index), destination = rect(target)
    let span = table.bounds.width * (target > index ? 1 : -1)
    // Applying layer animations keeps scroll offsets and table layout intact.
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    CATransaction.setCompletionBlock { [weak self] in
      guard let self, self.generation == token else { return }
      let page = self.target
      self.reset()
      if advance { self.commit?(page) }
    }
    render(to)
    if duration > 0 {
      let steps = 36
      let frames = (0...steps).map { step in
        PlayerMotion.tabIndicator(origin, destination, from + (to - from) * CGFloat(step) / CGFloat(steps))
      }
      func animate(_ layer: CALayer, _ key: String, _ values: [Any]) {
        let animation = CAKeyframeAnimation(keyPath: key)
        animation.duration = duration
        animation.timingFunction = .init(controlPoints: 0.25, 0.1, 0.25, 1)
        animation.values = values
        layer.add(animation, forKey: "tabs." + key)
      }
      animate(table.layer, "transform.translation.x", [-span * from, -span * to])
      animate(preview.layer, "transform.translation.x", [span * (1 - from), span * (1 - to)])
      animate(indicator.layer, "position.x", frames.map { $0.midX })
      animate(indicator.layer, "bounds.size.width", frames.map { $0.width })
    }
    CATransaction.commit()
  }

  func reset() {
    generation &+= 1
    settling = false
    neighbour?.removeFromSuperview()
    neighbour = nil
    table.layer.removeAnimation(forKey: "tabs.transform.translation.x")
    table.transform = .identity
    indicator.layer.removeAnimation(forKey: "tabs.position.x")
    indicator.layer.removeAnimation(forKey: "tabs.bounds.size.width")
    indicator.frame = rect(index)
  }
}
#endif
