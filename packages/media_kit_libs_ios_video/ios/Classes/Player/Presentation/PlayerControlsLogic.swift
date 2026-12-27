import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Line boxes in HeaderControl and LiveHeaderControl. The live title
/// explicitly uses height 1, the other Text widgets inherit bodyMedium.
struct PlayerTitleMetrics: Equatable {
  let title: CGFloat
  let detail: CGFloat
  let gap: CGFloat

  init(live: Bool, titleSize: CGFloat, detailSize: CGFloat, lineHeight: CGFloat = 1.43) {
    title = (titleSize * (live ? 1 : lineHeight)).rounded()
    detail = (detailSize * lineHeight).rounded()
    gap = live ? 5 : 0
  }
}

/// The two sides scale as one unit only when their intrinsic widths collide.
/// A title takes just the remaining space and never pushes the actions away.
struct PlayerBarGeometry {
  let scale: CGFloat
  let right: CGFloat
  let title: CGFloat

  init(available: CGFloat, leading: CGFloat, trailing: CGFloat, titled: Bool) {
    let room = max(0, available)
    let combined = max(0, leading + trailing)
    // In split view even the icon groups can exceed the available width.
    // A nonempty title must not make trailing controls overlap the back key.
    scale = combined == 0 ? 1 : min(1, room / combined)
    title = titled ? max(0, room - combined) : 0
    right = room - trailing * scale
  }

  /// Same anchor and screen margins as Material's positionDependentBox.
  static func tooltipOrigin(in bounds: CGSize, size: CGSize, anchor: CGPoint) -> CGPoint {
    let margin: CGFloat = 10, gap: CGFloat = 24
    let below = anchor.y + gap + size.height <= bounds.height - margin
    let above = anchor.y - gap - size.height >= margin
    let y = below || !above ? min(anchor.y + gap, bounds.height - margin) :
                              max(anchor.y - gap - size.height, margin)
    let free = bounds.width - size.width
    let x = free <= 2 * margin ? free / 2 : min(free - margin, max(margin, anchor.x - size.width / 2))
    return CGPoint(x: x, y: y)
  }

  /// BottomControl has 12 pt padding, a 34 pt transport row, a 7 pt
  /// gap, then a bottom-aligned stack of the slider, chapters and trend.
  static func bottomHeight(live: Bool, chapters: Bool, trend: Bool) -> CGFloat {
    if live { return 60 }
    let stack: CGFloat = max(14, (chapters ? 15 : 0) + (trend ? 12 : 0) + 8.75)
    return 65 + stack
  }

  // Match the tangent of the Flutter fl_chart line at each data point.
  // The initial point has no incoming segment, and the final point is
  // repeated as the last neighbour.
  static func trendTangent(previous: CGPoint, next: CGPoint) -> CGPoint {
    let factor: CGFloat = 0.35 / 2
    return CGPoint(x: (next.x - previous.x) * factor, y: (next.y - previous.y) * factor)
  }

  static func thinBar(_ policy: String, full: Bool, controls: Bool, seeking: Bool, live: Bool) -> Bool {
    guard !live && !controls else { return false }
    if seeking { return true }
    switch policy {
    case "alwaysShow": return true
    case "onlyShowFullScreen": return full
    case "onlyHideFullScreen": return !full
    default: return false
    }
  }
}

/// A discrete Slider only paints ticks when their centres are at least
/// three diameters apart. The custom track is 3 pt, the theme tick is 5 pt.
struct PlayerSliderScale {
  let minimum: Double
  let maximum: Double
  let step: Double
  let discrete: Bool

  func snapped(_ value: Double) -> Double {
    let result = step > 0 ? minimum + ((value - minimum) / step).rounded() * step : value
    return max(minimum, min(result, maximum))
  }

  func fraction(_ value: Double) -> CGFloat {
    guard maximum > minimum else { return 0 }
    return CGFloat(min(1, max(0, (value - minimum) / (maximum - minimum))))
  }

  func tickCount(width: CGFloat) -> Int {
    guard discrete, step > 0, maximum > minimum else { return 0 }
    let divisions = ((maximum - minimum) / step).rounded()
    guard divisions > 0, divisions * 15 <= Double(width - 3) else { return 0 }
    return Int(divisions) + 1
  }
}

struct PlayerGesture {
  enum Pan { case horizontal, brightness, volume, fullScreen }
  enum Tap { case center, left, right }
  let size: CGSize
  let locked: Bool
  let live: Bool
  let quick: Bool
  let levels: Bool
  let fullScreen: Bool
  let reverse: Bool

  init(size: CGSize, config: [String: Any]) {
    self.size = size
    locked = config["lock"] as? Bool == true
    live = config["live"] as? Bool == true
    quick = config["quick"] as? Bool == true
    levels = config["levels"] as? Bool == true
    fullScreen = config["slideFS"] as? Bool == true
    reverse = config["reverse"] as? Bool == true
  }

  func doubleTap(_ x: CGFloat) -> Tap? {
    if live || locked || size.width <= 0 { return nil }
    if !quick { return .center }
    if x < size.width / 4 { return .left }
    if x < size.width * 0.75 { return .center }
    return .right
  }

  func supportsPan(at point: CGPoint) -> Bool {
    !locked && point.x >= 25 && point.x <= size.width - 25 &&
      point.y >= 25 && point.y <= size.height - 25
  }

  func direction(from start: CGPoint, to end: CGPoint) -> Pan? {
    guard supportsPan(at: start) else { return nil }
    let x = abs(end.x - start.x), y = abs(end.y - start.y)
    if x * x + y * y < 1 { return nil }
    if x > 3 * y { return live ? nil : .horizontal }
    guard y > 3 * x else { return nil }
    if end.x < size.width / 3 { return levels ? .brightness : nil }
    if end.x >= size.width * 2 / 3 { return levels ? .volume : nil }
    return fullScreen ? .fullScreen : nil
  }

  func requestedScreen(dy: CGFloat, current: Bool) -> Bool? {
    guard !locked && fullScreen && abs(dy) > 2.5 else { return nil }
    let value = (dy < 0) != reverse
    return value == current ? nil : value
  }

  func isCancel(_ point: CGPoint) -> Bool {
    point.y <= size.height * 0.125 &&
      (point.x <= size.width * 0.125 || point.x >= size.width * 0.875)
  }

  func drag(origin: Double, distance: CGFloat, scale: Double, total: Double) -> Double {
    guard size.width > 0, total > 0, !live && !locked else { return origin }
    let delta = (scale * Double(distance / size.width)).rounded()
    return max(0, min(total, origin + delta))
  }

  static func bubble(point: CGPoint, item: CGRect, width: CGFloat, height: CGFloat,
                     count: Int) -> (frame: CGRect, arrowX: CGFloat, above: Bool) {
    let w = min(max(0, width - 16), CGFloat(count) * 40)
    let x = max(8, min(width - w - 8, point.x - w / 2))
    let above = item.maxY + 37 > height && item.minY >= 37
    let y = above ? item.minY - 37 : min(max(0, height - 35), item.maxY + 2)
    return (CGRect(x: x, y: y, width: w, height: 35), min(w - 6, max(6, point.x - x)), above)
  }
}
