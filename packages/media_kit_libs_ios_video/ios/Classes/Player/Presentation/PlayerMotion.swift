import Foundation

/// Logical seconds from the player widgets. Distances scale the duration
/// when an AnimationController reverses before it reaches an endpoint.
enum PlayerMotion {
  static let bars = 0.100
  static let playPause = 0.200
  static let hint = 0.150
  static let skipIn = 0.500
  static let skipSubmit = 0.400
  static let restore = 0.255
  static let panel = 0.350
  static let popup = 0.300
  static let dialog = 0.150
  static let tab = 0.300
  static let hold = 0.200
  static let triple = 1.200
  static let tripleReverse = 0.400

  // Material TabIndicatorAnimation.elastic moves the leading and trailing
  // edges independently. In a drag the controller value comes from touch.
  static func tabIndicator(_ from: CGRect, _ to: CGRect, _ fraction: CGFloat) -> CGRect {
    let angle = min(1, max(0, fraction)) * .pi / 2
    let fast = sin(angle), slow = 1 - cos(angle)
    let forward = to.midX > from.midX
    let left = from.minX + (to.minX - from.minX) * (forward ? slow : fast)
    let right = from.maxX + (to.maxX - from.maxX) * (forward ? fast : slow)
    return CGRect(x: left, y: from.minY, width: max(0, right - left), height: from.height)
  }

  static func inverseEaseInOut(_ position: Double) -> Double {
    if position <= 0 || position >= 1 { return min(1, max(0, position)) }
    var low = 0.0, high = 1.0
    for _ in 0..<17 {
      let mid = (low + high) * 0.5
      if easeInOut(mid) < position { low = mid } else { high = mid }
    }
    return (low + high) * 0.5
  }

  // Flutter Curves.easeInOut, evaluated at the controller's *absolute*
  // progress. A partial reverse must not start a fresh easing curve.
  static func easeInOut(_ progress: Double) -> Double {
    if progress <= 0 || progress >= 1 { return min(1, max(0, progress)) }
    var low = 0.0, high = 1.0
    for _ in 0..<18 {
      let t = (low + high) * 0.5
      let x = t * (1.26 + t * (-0.78 + t * 0.52))
      if x < progress { low = t } else { high = t }
    }
    let t = (low + high) * 0.5
    return t * t * (3 - 2 * t)
  }
}

struct PlayerTransition {
  let from: Double
  let to: Double
  let start: Double
  let duration: Double

  init(from: Double, to: Double, now: Double, fullDuration: Double, delay: Double = 0) {
    self.from = from
    self.to = to
    start = now + delay
    duration = abs(to - from) * fullDuration
  }

  func progress(at time: Double) -> Double {
    guard duration > 0 else { return to }
    let fraction = min(1, max(0, (time - start) / duration))
    return from + (to - from) * fraction
  }

  // PopupMenuRoute uses a shorter reverse interval only after it has
  // fully opened. An interrupted entrance runs the same curve backwards.
  var popupRate: Double { from == 1 && to == 0 ? 1.5 : 1 }

  func popupProgress(at time: Double) -> Double {
    min(1, progress(at: time) * popupRate)
  }

  /// Include the interpolated first point and all remaining Material frames.
  /// Re-spacing the remaining frames would change the curve on a quick tap.
  var iconFrames: [Double] {
    guard from != to else { return [to] }
    let n = PlayerPlayPause.frameCount - 1
    let intermediate = (1..<n).map { Double($0) / Double(n) }
      .filter { $0 > min(from, to) && $0 < max(from, to) }
    return [from] + (from < to ? intermediate : intermediate.reversed()) + [to]
  }
}

/// FlutterSubtitleView uses an AnimatedContainer. Every new target gets
/// 100 ms, including a reversal while a margin change is still in flight.
struct PlayerCaptionInset {
  static let duration = 0.100
  let target: CGFloat
  let initialOffset: CGFloat
  let start: Double

  init(_ target: CGFloat, replacing previous: PlayerCaptionInset?, now: Double) {
    self.target = target
    start = now
    initialOffset = previous.map { target - $0.target + $0.offset(at: now) } ?? 0
  }

  func offset(at now: Double) -> CGFloat {
    initialOffset * CGFloat(max(0, min(1, 1 - (now - start) / Self.duration)))
  }
}

/// The width, height, surface and each row of a Material popup have
/// separate intervals on the same linear controller.
struct PlayerPopupFrame {
  let progress: Double
  let rows: Int
  var unit: Double { 1 / (Double(rows) + 1.5) }
  var heightEnd: Double { unit * Double(max(1, rows)) }
  private func interval(_ start: Double, _ end: Double) -> Double {
    min(1, max(0, (progress - start) / (end - start)))
  }
  var width: Double { interval(0, unit) }
  var height: Double { interval(0, heightEnd) }
  var opacity: Double { interval(0, 1.0 / 3) }
  func fade(_ row: Int) -> ClosedRange<Double> {
    let start = Double(row + 1) * unit
    return start...min(1, start + 1.5 * unit)
  }
  func opacity(row: Int) -> Double {
    let range = fade(row)
    return interval(range.lowerBound, range.upperBound)
  }
}

/// The route positions the *current* surface each frame, while its child
/// stays at full size, aligned to the top trailing corner.
struct PlayerPopupLayout {
  let safe: CGRect
  let anchor: CGRect
  let alignRight: Bool
  let size: CGSize
  let scrollRange: CGFloat

  init(safe: CGRect, centerX: CGFloat, anchor: CGRect?, content: CGSize) {
    self.safe = safe
    let width = max(1, min(safe.width - 16, 280, ceil(max(112, content.width) / 56) * 56))
    let height = max(1, min(safe.height - 16, content.height))
    size = CGSize(width: width, height: height)
    let rect = anchor ?? CGRect(x: safe.midX - width / 2, y: safe.midY - height / 2,
                                width: width, height: height)
    self.anchor = rect
    // A point (Super Chat) uses equal leading and trailing distances.
    alignRight = rect.width > 0 && rect.midX > centerX
    scrollRange = max(0, content.height - height)
  }

  func scrollOffset(rowTop: CGFloat) -> CGFloat {
    min(scrollRange, max(0, rowTop))
  }

  /// Each interval is linear. Include exactly the instants when an edge
  /// reaches the safe area, so a 120 Hz frame can straddle that point
  /// without rounding the corner or changing the speed of the reveal.
  func keyTimes(_ slide: PlayerTransition, rows: Int, visible: [Int]) -> [Double] {
    guard slide.to != slide.from else { return [0, 1] }
    let frame = PlayerPopupFrame(progress: 0, rows: rows)
    let roomX = alignRight ? anchor.maxX - safe.minX - 8 : safe.maxX - anchor.minX - 8
    let roomY = safe.maxY - 8 - anchor.minY
    var stops = [1.0, 1.0 / 3, frame.unit, frame.heightEnd]
    if roomX > 0 && roomX < size.width { stops.append(frame.unit * Double(roomX / size.width)) }
    if roomY > 0 && roomY < size.height { stops.append(frame.heightEnd * Double(roomY / size.height)) }
    for row in visible {
      let fade = frame.fade(row)
      stops.append(contentsOf: [fade.lowerBound, fade.upperBound])
    }
    var times: Set<Double> = [0, 1]
    for stop in stops {
      let t = (stop / slide.popupRate - slide.from) / (slide.to - slide.from)
      if t > 0 && t < 1 { times.insert(t) }
    }
    return times.sorted()
  }

  func surface(_ frame: PlayerPopupFrame) -> CGRect {
    let width = size.width * CGFloat(frame.width)
    let height = size.height * CGFloat(frame.height)
    let x = alignRight ? anchor.maxX - width : anchor.minX
    return CGRect(x: min(safe.maxX - 8 - width, max(safe.minX + 8, x)),
                  y: min(safe.maxY - 8 - height, max(safe.minY + 8, anchor.minY)),
                  width: width, height: height)
  }

  func contentFrame(in rect: CGRect) -> CGRect {
    CGRect(x: rect.maxX - size.width, y: rect.minY, width: size.width, height: size.height)
  }
}

struct PlayerIconTrack {
  let indices: [Int]
  let opacity: [Double]
  let frames: [[Double]]

  func sample(_ progress: Double) -> (points: [Double], opacity: Double) {
    let index = min(1, max(0, progress)) * Double(frames.count - 1)
    let low = Int(index), high = min(low + 1, frames.count - 1)
    let f = index - Double(low)
    if f == 0 { return (frames[low], opacity[low]) }
    let points = zip(frames[low], frames[high]).map { $0 + ($1 - $0) * f }
    return (points, opacity[low] + (opacity[high] - opacity[low]) * f)
  }
}
