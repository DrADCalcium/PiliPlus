import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Coordinates are UIKit points. Fit precedes gesture zoom. Flips operate
/// in viewport space after rotation, exactly like the original video-only
/// transform. Overlay coordinates are never changed.
struct VideoGeometry {
  enum Fit: String, CaseIterable {
    case fill, contain, cover, fitWidth, fitHeight, none, scaleDown, ratio_4x3, ratio_16x9
  }
  var fit: Fit = .contain
  var quarterTurns = 0
  var flipX = false
  var flipY = false
  var shrink = false
  var align = CGPoint.zero
  var zoom: CGFloat = 1
  var offset = CGPoint.zero
  var source = CGSize.zero
  var viewport = CGSize.zero

  var swapped: Bool { quarterTurns & 1 != 0 }

  var fitted: CGSize {
    guard source.width > 0, source.height > 0, viewport.width > 0, viewport.height > 0 else {
      return viewport
    }
    var w = swapped ? source.height : source.width
    let h = swapped ? source.width : source.height
    if fit == .fill { return viewport }
    if fit == .ratio_4x3 { w = h * 4 / 3 }
    if fit == .ratio_16x9 { w = h * 16 / 9 }
    let x = viewport.width / w, y = viewport.height / h
    let scale: CGFloat
    switch fit {
    case .cover: scale = max(x, y)
    case .fitWidth: scale = x
    case .fitHeight: scale = y
    case .none: scale = 1
    case .scaleDown: scale = min(1, x, y)
    default: scale = min(x, y)
    }
    return CGSize(width: w * scale, height: h * scale)
  }

  var frame: CGRect {
    let size = fitted
    let x = (viewport.width - size.width) * align.x / 2
    let y = (viewport.height - size.height) * align.y / 2
    return CGRect(x: (viewport.width - size.width * zoom) / 2 + x + offset.x,
                  y: (viewport.height - size.height * zoom) / 2 + y + offset.y,
                  width: size.width * zoom, height: size.height * zoom)
  }

  mutating func normalize() {
    let minimum: CGFloat = shrink ? 0.75 : 1
    zoom = zoom.isFinite ? max(minimum, min(zoom, 2)) : 1
    let size = fitted
    func clamp(_ value: CGFloat, _ edge: CGFloat, _ length: CGFloat) -> CGFloat {
      guard value.isFinite else { return 0 }
      let maxPan = max(0, (length * zoom - edge) / 2)
      return max(-maxPan, min(value, maxPan))
    }
    offset = CGPoint(x: clamp(offset.x, viewport.width, size.width),
                     y: clamp(offset.y, viewport.height, size.height))
  }

  mutating func pinch(factor: CGFloat, previous: CGPoint, current: CGPoint) {
    guard factor.isFinite, factor > 0, zoom > 0 else { return }
    let center = CGPoint(x: frame.midX, y: frame.midY)
    let next = min(2, max(shrink ? 0.75 : 1, zoom * factor))
    let ratio = next / zoom
    offset.x += current.x - previous.x + (previous.x - center.x) * (1 - ratio)
    offset.y += current.y - previous.y + (previous.y - center.y) * (1 - ratio)
    zoom = next
    normalize()
  }

  mutating func reset() {
    zoom = 1
    offset = .zero
  }
}
