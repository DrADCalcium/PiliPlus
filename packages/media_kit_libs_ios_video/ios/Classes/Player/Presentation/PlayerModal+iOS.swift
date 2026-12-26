#if os(iOS)
import UIKit

/// A Flutter route may be popped before its entrance completes. User
/// cancellation reverses the visible motion. Host teardown invalidates
/// the pending completion and synchronously returns a cancelled result.
class PlayerModal: UIView {
  enum Style {
    case dialog, coins, publish
    var duration: TimeInterval {
      switch self {
      case .dialog: return PlayerMotion.dialog
      case .coins: return 0.225
      case .publish: return 0.5
      }
    }
  }
  private var style = Style.dialog
  private weak var sheet: UIView?
  private weak var scrim: UIView?
  private var forced = false
  private var generation = 0
  private(set) var dismissing = false

  func enter(_ style: Style, sheet: UIView? = nil, scrim: UIView? = nil) {
    self.style = style
    self.sheet = sheet
    self.scrim = scrim
    animate(show: true, completion: nil)
  }

  func leave(_ completion: @escaping () -> Void) {
    guard !dismissing else { return }
    dismissing = true
    // Keep the scrim in the hit-test path until the last frame.
    for view in subviews { view.isUserInteractionEnabled = false }
    animate(show: false, completion: completion)
  }

  @objc func cancel() { removeFromSuperview() }

  func tearDown() {
    forced = true
    generation &+= 1
    dismissing = false
    cancel()
  }

  private func animate(show: Bool, completion: (() -> Void)?) {
    generation &+= 1
    let token = generation
    guard !forced, window != nil, !UIAccessibility.isReduceMotionEnabled else {
      completion?()
      return
    }
    let fade = scrim?.layer ?? layer
    let from = show ? 0 : Double(fade.presentation()?.opacity ?? 1)
    let duration = style.duration * (show ? 1 : from)
    guard duration > 0 else { completion?(); return }
    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak self] in
      guard let self, self.generation == token else { return }
      completion?()
    }
    func add(_ layer: CALayer, _ path: String, from: Double, to: Double) {
      let animation = CABasicAnimation(keyPath: path)
      animation.fromValue = from
      animation.toValue = to
      animation.duration = duration
      animation.isRemovedOnCompletion = show
      animation.fillMode = .both
      if style == .dialog {
        animation.timingFunction = show ? .init(controlPoints: 0, 0, 0.58, 1) :
                                          .init(controlPoints: 0.42, 0, 1, 1)
      } else {
        animation.timingFunction = .init(name: .linear)
      }
      layer.add(animation, forKey: "modal")
    }
    add(fade, "opacity", from: from, to: show ? 1 : 0)
    if let sheet {
      let distance = Double(bounds.height)
      add(sheet.layer, "transform.translation.y", from: distance * (1 - from), to: show ? 0 : distance)
    }
    CATransaction.commit()
  }

  override func accessibilityPerformEscape() -> Bool { cancel(); return true }
}
#endif
