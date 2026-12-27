#if os(iOS)
import UIKit

/// A single gesture owner for the whole video region. Controls and panels
/// handle their touches first. Pinching cancels every pending one-finger action.
final class PlayerGestures: NSObject, UIGestureRecognizerDelegate {
  private weak var surface: PlayerControls?
  private var start = CGPoint.zero
  private var previous = CGPoint.zero
  private var pan: PlayerGesture.Pan?
  private var seekOrigin = 0.0
  private var caption = false
  private var switched = false
  private var holding = false
  private var multi = false
  private let longPress = UILongPressGestureRecognizer()
  private let single = UITapGestureRecognizer()
  private let twice = UITapGestureRecognizer()
  private let motion = UIPanGestureRecognizer()
  private let pinch = UIPinchGestureRecognizer()

  init(_ surface: PlayerControls) {
    self.surface = surface
    super.init()
    single.addTarget(self, action: #selector(tapped(_:)))
    twice.numberOfTapsRequired = 2
    twice.addTarget(self, action: #selector(doubleTapped(_:)))
    single.require(toFail: twice)
    motion.maximumNumberOfTouches = 1
    motion.addTarget(self, action: #selector(panned(_:)))
    pinch.addTarget(self, action: #selector(pinched(_:)))
    longPress.addTarget(self, action: #selector(held(_:)))
    for gesture in [single, twice, motion, pinch, longPress] as [UIGestureRecognizer] {
      gesture.delegate = self
      surface.addGestureRecognizer(gesture)
    }
  }

  func configure() {
    guard let host = surface else { return }
    let lock = host.config.flag("lock")
    if lock { cancel() }
    let vod = !lock && !host.config.flag("live")
    twice.isEnabled = vod && !host.skipping
    longPress.isEnabled = vod
    longPress.minimumPressDuration = host.config.flag("tapDm") ? 0.3 : 0.5
    motion.isEnabled = !lock
    pinch.isEnabled = !lock && host.config.flag("zoom")
  }

  func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    guard let host = surface else { return false }
    host.tooltip.dismiss()
    var node = touch.view
    while let view = node, view !== host {
      if view is UIControl || view is UIScrollView || view === host.panel { return false }
      node = view.superview
    }
    let point = touch.location(in: host)
    if recognizer === motion {
      if host.canvas.captions.draggable && host.canvas.captions.hasText &&
         host.canvas.captions.textFrame.contains(point) { return true }
      return host.rules.supportsPan(at: point)
    }
    if recognizer === pinch && point.x < 25 { return false }
    return true
  }

  func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                         shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
    (recognizer === pinch || other === pinch) && recognizer.view === other.view
  }

  @objc private func tapped(_ tap: UITapGestureRecognizer) {
    guard let host = surface, !multi else { return }
    let point = tap.location(in: host)
    if host.dismissMessage() { return }
    if host.skipping && host.extendSkip(point) { return }
    if !host.config.flag("lock") && host.config.flag("tapDm") && host.config.flag("showDm"),
       var hit = host.canvas.hit(point) {
      hit["tapX"] = point.x
      hit["tapY"] = point.y
      host.emit("dmHit", hit)
      return
    }
    host.action("chrome", "tap")
  }

  @objc private func doubleTapped(_ tap: UITapGestureRecognizer) {
    guard let host = surface, !multi, let zone = host.rules.doubleTap(tap.location(in: host).x) else { return }
    _ = host.dismissMessage()
    if zone == .center { host.action("playOrPause", "tap") }
    else { host.skip(forward: zone == .right) }
  }

  @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
    guard let host = surface else { return }
    switch recognizer.state {
    case .began:
      guard !multi && !host.config.flag("lock") else { return }
      _ = host.dismissMessage()
      holding = true
      host.emit("hold", ["active": true])
    case .changed:
      if !host.bounds.contains(recognizer.location(in: host)) { release() }
    case .ended, .cancelled, .failed: release()
    default: break
    }
  }

  private func release() {
    if holding { holding = false; surface?.emit("hold", ["active":false]) }
  }

  @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
    guard let host = surface, let viewport = VideoViewport.find(host.viewport) else { return }
    let location = gesture.location(in: host)
    switch gesture.state {
    case .began:
      cancel()
      multi = true
      previous = location
      gesture.scale = 1
    case .changed:
      guard multi && gesture.numberOfTouches >= 2 else { return }
      viewport.pinch(gesture.scale, from: previous, to: location)
      previous = location
      gesture.scale = 1
      host.updateRestore()
    case .cancelled, .ended, .failed:
      multi = false
      host.updateRestore()
    default: break
    }
  }

  @objc private func panned(_ gesture: UIPanGestureRecognizer) {
    guard let host = surface, !multi else { return }
    let point = gesture.location(in: host)
    switch gesture.state {
    case .began:
      _ = host.dismissMessage()
      let delta = gesture.translation(in: host)
      start = CGPoint(x: point.x - delta.x, y: point.y - delta.y)
      previous = start
      pan = nil
      switched = false
      caption = host.canvas.captions.beginDrag(start)
      fallthrough
    case .changed:
      if caption { host.canvas.captions.drag(point.y - start.y); return }
      if pan == nil {
        guard let direction = host.rules.direction(from: start, to: point) else { return }
        pan = direction
        switch direction {
        case .brightness, .volume:
          host.emit("level", ["phase":"begin", "brightness":direction == .brightness,
                              "delta":point.y - start.y])
        case .horizontal:
          seekOrigin = host.progress.position
          host.seek("begin", seekOrigin)
        case .fullScreen: break
        }
        previous = point
        return
      }
      switch pan {
      case .horizontal:
        let cancel = host.rules.isCancel(point)
        let value = host.rules.drag(origin: seekOrigin, distance: point.x - start.x,
                                    scale: host.config.value("slider"), total: host.progress.total)
        host.seek(cancel ? "corner" : "move", value)
      case .brightness, .volume: host.emit("level", ["phase":"move","delta":point.y - previous.y])
      case .fullScreen:
        if !switched, let enabled = host.rules.requestedScreen(dy: point.y - start.y, current: host.config.flag("full")) {
          switched = true
          host.emit("screen", ["full":enabled])
        }
      case nil: break
      }
      previous = point
    case .ended, .failed, .cancelled:
      finish(cancel: gesture.state != .ended)
    default: break
    }
  }

  private func finish(cancel: Bool) {
    guard let host = surface else { return }
    if caption { host.canvas.captions.endDrag(cancelled: cancel); caption = false }
    if pan == .horizontal {
      host.seek(cancel || host.corner ? "cancel" : "commit", host.progress.current)
    } else if pan == .brightness || pan == .volume {
      host.emit("level", ["phase":cancel ? "cancel" : "end"])
    }
    pan = nil
  }

  func cancel() {
    release()
    finish(cancel: true)
    multi = false
    _ = surface?.dismissMessage()
    if surface?.progress.isTracking == true { surface?.progress.cancelTracking(with: nil) }
  }
}
#endif
