#if os(iOS)
import UIKit

/// UI work occurs only at a message boundary or player state change. Core
/// Animation interpolates between endpoints on its own media time base.
final class OverlayCanvas: UIView {
  private final class Item {
    let message: OverlayMessage
    let layer: CALayer
    var frame: DanmakuTracks.Frame
    var held: Double?
    init(_ msg: OverlayMessage, _ layer: CALayer, _ frame: DanmakuTracks.Frame) {
      self.message = msg
      self.layer = layer
      self.frame = frame
    }
  }

  let captions = PlayerCaptions()
  private let plane = CALayer()
  private var clock = OverlayTime()
  private var style = DanmakuStyle()
  private let glyphs = OverlayGlyphs()
  private var tracks = DanmakuTracks()
  private var queue = OverlayQueue()
  private var active = [Item]()
  private var free = [CALayer]()
  private var timer: DispatchWorkItem?
  private var lastSize = CGSize.zero
  private var paused = true
  private var background = false
  private var requestedSpeed = 0.0
  private var seek = -1
  private var accepted = 0
  private var placed = 0
  private var rejected = 0
  private var expired = 0
  private var refreshListeners = [NSObjectProtocol]()
  private var held: Item?
  var onCloseMenu: (() -> Void)?
  var live = false
  var mediaTime: Double { clock.at(CACurrentMediaTime()) }
  var summary: [String: Any] {
    ["queued": accepted, "placed": placed, "blocked": rejected, "expired": expired,
     "visible": active.count, "lanes": style.lanes(height: Double(bounds.height)),
     "mainRasters": glyphs.mainRasters,
     "ids": active.map { $0.message.id }, "caption": captions.hasText,
     "media": mediaTime, "rate": clock.rate, "attached": window != nil,
     "width": bounds.width, "height": bounds.height]
  }

  init() {
    super.init(frame: .zero)
    backgroundColor = .clear
    isUserInteractionEnabled = false
    clipsToBounds = true
    plane.speed = 0
    layer.addSublayer(plane)
    addSubview(captions)
    let center = NotificationCenter.default
    for name in [UIApplication.didEnterBackgroundNotification, UIApplication.willEnterForegroundNotification] {
      refreshListeners.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
        guard let self else { return }
        self.background = note.name == UIApplication.didEnterBackgroundNotification
        if self.background { self.glyphs.cancelPreload() }
        self.applyClock(self.mediaTime, force: true)
      })
    }
  }

  required init?(coder: NSCoder) { nil }

  deinit {
    timer?.cancel()
    for observer in refreshListeners { NotificationCenter.default.removeObserver(observer) }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    captions.frame = bounds
    guard bounds.size != lastSize else { return }
    lastSize = bounds.size
    plane.frame = bounds
    reflow()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    applyClock(mediaTime, force: true)
  }

  func engine(media: Double, speed: Double, seek: Int? = nil) {
    let moved = seek.map { self.seek != $0 } ?? false
    if let seek { self.seek = seek }
    requestedSpeed = speed
    applyClock(media, force: moved)
  }

  private func applyClock(_ time: Double, force: Bool) {
    let now = CACurrentMediaTime()
    let speed = background || window == nil ? 0 : requestedSpeed
    guard clock.sync(media: time, host: now, rate: speed, force: force) else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    setPlaneRate()
    CATransaction.commit()
    update()
  }

  private func setPlaneRate() {
    plane.speed = Float(paused ? 0 : clock.rate)
    plane.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil)
    plane.timeOffset = mediaTime
  }

  func command(_ method: String, _ args: [String: Any]) -> Any? {
    switch method {
    case "style":
      let next = DanmakuStyle(args)
      if style != next { style = next; reflow() }
      if let opacity = args["opacity"] as? NSNumber {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.1)
        plane.opacity = min(1, max(0, opacity.floatValue))
        CATransaction.commit()
      }
    case "running":
      let shouldPause = args["running"] as? Bool != true
      if shouldPause != paused {
        paused = shouldPause
        setPlaneRate()
        update()
      }
    case "clear":
      guard let epoch = args["epoch"] as? Int, epoch >= queue.epoch else { return false }
      clear()
      queue.reset(epoch)
      update()
    case "messages":
      guard let epoch = args["epoch"] as? Int, epoch == queue.epoch,
            let batch = args["batch"] as? [[String: Any]] else { return false }
      let now = mediaTime
      let immediate = args["immediate"] as? Bool == true
      // Never replay a live chat backlog after returning to the foreground.
      if live && (paused || background) { return false }
      let messages = batch.compactMap { OverlayMessage($0, liveTime: immediate ? now : nil) }
      let inserted = queue.enqueue(messages, epoch: epoch, now: now)
      guard inserted > 0 else { return true }
      accepted += inserted
      update()
      if !immediate && !background && window != nil {
        glyphs.prepare(messages, after: now, tracks: tracks, size: bounds.size,
                       style: style, scale: traitCollection.displayScale)
      }
    case "subtitle", "cues":
      captions.configure(method, args)
      update()
    case "stats": return summary
    case "resumeMessage": resume()
    case "hit":
      guard let x = args["x"] as? Double, let y = args["y"] as? Double else { return nil }
      return hit(CGPoint(x: x, y: y))
    default: return nil
    }
    return true
  }

  private func reflow() {
    guard bounds.width > 0, bounds.height > 0 else { return }
    let items = active.map { ($0.message, $0.frame.start) }
    clear()
    for (item, start) in items { place(item, start: start, recount: false) }
    update()
  }

  private func clear() {
    glyphs.cancelPreload()
    resume()
    for item in active { recycle(item) }
    tracks = DanmakuTracks()
    active.removeAll(keepingCapacity: true)
  }

  private func recycle(_ item: Item) {
    item.layer.removeFromSuperlayer()
    item.layer.removeAllAnimations()
    item.layer.contents = nil
    if free.count < 96 { free.append(item.layer) }
  }

  private func update() {
    timer?.cancel()
    timer = nil
    guard !background, window != nil, bounds.width > 0, bounds.height > 0 else { return }
    let now = mediaTime
    var next = captions.update(at: now) ?? .infinity
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if !paused {
      while let msg = queue.pop(until: now + 0.001) {
        if now - msg.time > (live ? 1 : 2) { expired += 1; continue }
        place(msg, start: msg.time, recount: true)
      }
      if let future = queue.next { next = min(next, future) }
      for index in active.indices.reversed() {
        let item = active[index]
        guard item.held == nil else { continue }
        if item.frame.end <= now {
          recycle(item)
          active.remove(at: index)
        } else { next = min(next, item.frame.end) }
      }
    }
    CATransaction.commit()
    guard clock.rate > 0, next.isFinite else { return }
    let work = DispatchWorkItem { [weak self] in self?.update() }
    timer = work
    DispatchQueue.main.asyncAfter(deadline: .now() + min(3600, max(0.002, (next - now) / clock.rate)),
                                  execute: work)
  }

  private func place(_ msg: OverlayMessage, start: Double, recount: Bool) {
    var prepared: UIImage?
    func glyphWidth() -> Double {
      prepared = glyphs.image(msg, style: style, scale: traitCollection.displayScale)
      return Double(prepared?.size.width ?? 0)
    }
    guard let frame = tracks.place(msg, at: start, width: glyphWidth(),
                                   size: bounds.size, style: style),
          let glyph = prepared else { if recount { rejected += 1 }; return }
    if recount { placed += 1 }
    let sub = free.popLast() ?? CALayer()
    sub.anchorPoint = .zero
    sub.bounds = CGRect(origin: .zero, size: glyph.size)
    sub.contents = glyph.cgImage
    sub.contentsScale = glyph.scale
    sub.transform = CATransform3DIdentity
    sub.opacity = 1
    sub.timeOffset = 0
    sub.beginTime = 0
    sub.speed = 1
    let item = Item(msg, sub, frame)
    plane.addSublayer(sub)
    animate(item)
    active.append(item)
  }

  private func animate(_ item: Item) {
    let layer = item.layer
    let frame = item.frame
    func add(_ key: String, _ a: Any, _ b: Any, duration: Double, delay: Double = 0, ease: Bool = false) {
      let motion = CABasicAnimation(keyPath: key)
      motion.fromValue = a
      motion.toValue = b
      motion.duration = max(0.001, duration)
      motion.fillMode = .both
      motion.isRemovedOnCompletion = false
      motion.beginTime = max(0.000001, frame.start + delay)
      motion.timingFunction = ease ? CAMediaTimingFunction(controlPoints: 0.55, 0.055, 0.675, 0.19) : .init(name: .linear)
      layer.add(motion, forKey: key)
    }
    if let motion = item.message.motion {
      func number(_ key: String, _ fallback: Double = 0) -> Double {
        guard let value = (motion[key] as? NSNumber)?.doubleValue, value.isFinite else { return fallback }
        return value
      }
      if let matrix = motion["matrix"] as? [Double], matrix.count == 16, matrix.allSatisfy(\.isFinite) {
        layer.transform = CATransform3D(
          m11: matrix[0], m12: matrix[1], m13: matrix[2], m14: matrix[3],
          m21: matrix[4], m22: matrix[5], m23: matrix[6], m24: matrix[7],
          m31: matrix[8], m32: matrix[9], m33: matrix[10], m34: matrix[11],
          m41: matrix[12], m42: matrix[13], m43: matrix[14], m44: matrix[15])
      } else { layer.transform = CATransform3DMakeRotation(number("angle"), 0, 0, 1) }
      let from = CGPoint(x: number("x") * bounds.width, y: 4 + number("y") * (bounds.height - 4))
      let to = CGPoint(x: number("endX") * bounds.width, y: 4 + number("endY") * (bounds.height - 4))
      layer.position = to
      add("position", from, to, duration: number("move") / 1000, delay: number("delay") / 1000,
          ease: motion["ease"] as? Bool == true)
      add("opacity", number("alpha", 1), number("endAlpha", 1), duration: frame.duration)
    } else {
      let y = 4 + (CGFloat(frame.lane) + 0.5) * CGFloat(style.line) - layer.bounds.height / 2
      let x = frame.x(at: frame.end, width: Double(bounds.width))
      layer.position = CGPoint(x: x, y: y)
      if frame.scrolling { add("position.x", bounds.width, x, duration: frame.duration) }
    }
  }

  func hit(_ point: CGPoint) -> [String: Any]? {
    resume()
    guard !paused || !active.isEmpty, plane.opacity > 0 else { return nil }
    for item in active.reversed() {
      let shown = item.layer.presentation() ?? item.layer
      let rect = shown.frame
      if rect.contains(point) && shown.opacity > 0 {
        let now = mediaTime
        item.held = now
        held = item
        tracks.suspend(item.message.id)
        item.layer.speed = 0
        item.layer.timeOffset = now
        return ["id": item.message.id, "x": rect.minX, "y": rect.minY,
                "w": rect.width, "h": rect.height]
      }
    }
    return nil
  }

  func resume() {
    guard let item = held, let at = item.held else { return }
    held = nil
    item.held = nil
    item.frame.start += max(0, mediaTime - at)
    tracks.resume(item.frame)
    item.layer.timeOffset = 0
    item.layer.speed = 1
    item.layer.removeAllAnimations()
    animate(item)
    onCloseMenu?()
    update()
  }
}
#endif
