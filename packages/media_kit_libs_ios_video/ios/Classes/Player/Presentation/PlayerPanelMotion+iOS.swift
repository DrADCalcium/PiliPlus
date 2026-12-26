#if os(iOS)
import UIKit

/// Mirrors PublishRoute and material_ui's PopupMenuRoute. The panel owns
/// this object and can invalidate every pending completion on a route pop.
final class PlayerPanelMotion {
  private var movement: PlayerTransition?
  private var serial = 0
  private var opening = true
  private var menu = false
  private var isPortrait = false
  private var dragOrigin: CGFloat?
  private let clip = CALayer()
  private weak var container: UIView?
  private weak var shade: UIView?
  private weak var table: UITableView?

  func attach(_ box: UIView, shade: UIView, table: UITableView, popup: Bool) {
    container = box
    self.shade = shade
    self.table = table
    menu = popup
    clip.backgroundColor = UIColor.black.cgColor
    clip.anchorPoint = CGPoint(x: 1, y: 0)
    clip.cornerRadius = box.layer.cornerRadius
  }

  private func current(_ now: Double) -> Double {
    guard let movement else { return 0 }
    let raw = movement.progress(at: now)
    if menu && !opening && movement.from == 1 { return min(1, raw * 1.5) }
    return raw
  }

  func invalidate() {
    serial &+= 1
    dragOrigin = nil
    movement = nil
    container?.layer.mask = nil
    container?.layer.removeAnimation(forKey: "panel")
    shade?.layer.removeAnimation(forKey: "scrim")
    clip.removeAnimation(forKey: "reveal")
    table?.visibleCells.forEach { $0.layer.removeAnimation(forKey: "item") }
  }

  func resized() {
    guard let box = container, let parent = box.superview else { return }
    let portrait = parent.bounds.height > parent.bounds.width
    guard opening, let movement else { return }
    if menu || portrait != isPortrait || dragOrigin != nil {
      invalidate()
      box.transform = .identity
      shade?.alpha = 1
      self.movement = PlayerTransition(from: 1, to: 1, now: movement.start, fullDuration: 0)
      isPortrait = portrait
    }
  }

  func transition(open: Bool, completion: (() -> Void)? = nil) {
    guard let box = container, let parent = box.superview, let shade, let table else {
      completion?()
      return
    }
    let now = box.layer.convertTime(CACurrentMediaTime(), from: nil)
    let start = current(now)
    invalidate()
    let token = serial
    opening = open
    isPortrait = parent.bounds.height > parent.bounds.width
    let duration = menu ? PlayerMotion.popup : PlayerMotion.panel
    let slide = PlayerTransition(from: start, to: open ? 1 : 0, now: now, fullDuration: duration)
    movement = slide
    box.transform = .identity
    shade.alpha = 1
    guard slide.duration > 0, !UIAccessibility.isReduceMotionEnabled else {
      movement = PlayerTransition(from: slide.to, to: slide.to, now: now, fullDuration: 0)
      completion?()
      return
    }
    // Encode the Flutter intervals once; CA interpolates between points.
    // No display link or per-frame layout during opening and dismissal.
    let steps = 60
    let raw = (0...steps).map { i in current(now + slide.duration * Double(i) / Double(steps)) }
    func add(_ layer: CALayer, _ key: String, path: String, values: [Any]) {
      let animation = CAKeyframeAnimation(keyPath: path)
      animation.values = values
      animation.duration = slide.duration
      animation.beginTime = now
      animation.fillMode = .both
      animation.isRemovedOnCompletion = open
      animation.calculationMode = .linear
      layer.add(animation, forKey: key)
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    CATransaction.setCompletionBlock { [weak self] in
      guard let self, self.serial == token else { return }
      self.container?.layer.mask = nil
      completion?()
    }
    if menu {
      let count = table.numberOfRows(inSection: 0)
      let frames = raw.map { PlayerPopupFrame(progress: $0, rows: count) }
      clip.frame = box.bounds
      box.layer.mask = clip
      add(clip, "reveal", path: "bounds", values: frames.map { frame in
        NSValue(cgRect: CGRect(x: 0, y: 0, width: box.bounds.width * CGFloat(frame.width),
                               height: box.bounds.height * CGFloat(frame.height)))
      })
      add(box.layer, "panel", path: "opacity", values: frames.map { NSNumber(value: $0.opacity) })
      for cell in table.visibleCells {
        guard let index = table.indexPath(for: cell)?.row else { continue }
        add(cell.layer, "item", path: "opacity", values: frames.map { NSNumber(value: $0.opacity(row: index)) })
      }
    } else {
      // SlideTransition wraps the entire SafeArea, not just the card.
      let distance = Double(isPortrait ? parent.bounds.height : parent.bounds.width)
      let eased = raw.map(PlayerMotion.easeInOut)
      add(box.layer, "panel", path: isPortrait ? "transform.translation.y" : "transform.translation.x",
          values: eased.map { NSNumber(value: distance * (1 - $0)) })
      add(shade.layer, "scrim", path: "opacity", values: eased.map { NSNumber(value: $0) })
    }
    CATransaction.commit()
  }

  /// Keep the existing title-bar swipe. A cancelled swipe resumes from the
  /// visible position and never sends a selection to the parent.
  func drag(_ gesture: UIPanGestureRecognizer) -> Bool {
    guard let box = container, let parent = box.superview, !menu, opening else { return false }
    let distance = max(1, isPortrait ? parent.bounds.height : parent.bounds.width)
    let now = box.layer.convertTime(CACurrentMediaTime(), from: nil)
    let point = gesture.translation(in: parent)
    switch gesture.state {
    case .began:
      let start = CGFloat(1 - PlayerMotion.easeInOut(current(now))) * distance
      invalidate()
      dragOrigin = start
      fallthrough
    case .changed, .ended, .failed, .cancelled:
      guard let origin = dragOrigin else { return false }
      let delta = isPortrait ? point.y : point.x
      let amount = min(distance, max(0, origin + delta))
      let fraction = 1 - Double(amount / distance)
      box.transform = CGAffineTransform(translationX: isPortrait ? 0 : amount, y: isPortrait ? amount : 0)
      shade?.alpha = CGFloat(fraction)
      let t = PlayerMotion.inverseEaseInOut(fraction)
      movement = PlayerTransition(from: t, to: t, now: now, fullDuration: 0)
      if gesture.state == .ended && delta > 38 { return true }
      if gesture.state != .began && gesture.state != .changed { transition(open: true) }
    default: break
    }
    return false
  }
}
#endif
