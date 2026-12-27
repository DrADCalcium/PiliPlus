#if os(iOS)
import UIKit

enum PlayerTime {
  static func format(_ milliseconds: Double) -> String {
    let t = Int(max(0, min(1e12, milliseconds.isFinite ? milliseconds : 0)) / 1000)
    let minutes = String(format: "%02d:%02d", t / 60 % 60, t % 60)
    return t < 3600 ? minutes : String(format: "%02d:", t / 3600) + minutes
  }

  static func label(_ label: UILabel, position: Double, total: Double, size: CGFloat) {
    let text = format(position) + "\n" + format(total)
    guard label.text != text || label.font.pointSize != size else { return }
    let style = NSMutableParagraphStyle()
    style.minimumLineHeight = 1.4 * size
    style.maximumLineHeight = 1.4 * size
    style.alignment = .right
    let font = UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
    let value = NSMutableAttributedString(string: text, attributes: [
      .font: font, .paragraphStyle: style, .foregroundColor: UIColor.white
    ])
    let last = format(total).utf16.count
    value.addAttribute(.foregroundColor, value: UIColor(piliARGB: 0xffd0d0d0),
                       range: NSRange(location: value.length - last, length: last))
    label.numberOfLines = 2
    label.attributedText = value
    label.accessibilityLabel = text
  }
}

final class PlayerScrubber: UIControl {
  private(set) var total = 0.0
  private(set) var position = 0.0
  private var buffered = 0.0
  private var preview: Double?
  var current: Double { preview ?? position }
  var onSeek: ((String, Double) -> Void)?
  var thin = false { didSet { if thin != oldValue { markers.contents = nil; setNeedsDisplay() } } }
  var accent = UIColor.white
  private var segments = [PlayerMap]()
  private var chapters = [PlayerMap]()
  private var trend = [CGFloat]()
  private var maxTrend: CGFloat = 0
  var hasChapters: Bool { !chapters.isEmpty }
  var hasTrend: Bool { !trend.isEmpty }
  var trackY: CGFloat { bounds.height - (thin ? 2.5 : 7) }
  private let markers = CALayer()
  private let thumb = CAShapeLayer()
  private let glow = CAShapeLayer()

  init() {
    super.init(frame: .zero)
    backgroundColor = .clear
    isOpaque = false
    isAccessibilityElement = true
    accessibilityIdentifier = "player.progress"
    accessibilityLabel = "播放进度"
    accessibilityTraits = .adjustable
    contentMode = .redraw
    layer.addSublayer(markers)
    layer.addSublayer(glow)
    layer.addSublayer(thumb)
  }

  required init?(coder: NSCoder) { nil }

  func configure(_ state: PlayerMap) {
    accent = state.color("accent")
    segments = state["segments"] as? [PlayerMap] ?? []
    chapters = state["chapters"] as? [PlayerMap] ?? []
    trend = (state["trend"] as? [NSNumber] ?? []).map { CGFloat($0.doubleValue) }
    maxTrend = trend.max() ?? 0
    markers.contents = nil
    setNeedsDisplay()
  }

  func progress(_ ms: Double, total: Double, buffered: Double) {
    guard total != self.total || position != ms || buffered != self.buffered else { return }
    self.total = total
    self.buffered = buffered
    position = ms
    if !thin { accessibilityValue = PlayerTime.format(current) + " / " + PlayerTime.format(total) }
    if !isHidden && superview?.isHidden == false { setNeedsDisplay() }
  }

  func show(_ ms: Double?) {
    preview = ms
    if !isHidden { setNeedsDisplay() }
  }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    guard bounds.contains(point) else { return false }
    if thin {
      let chapterY = trackY - 16.75
      return hasChapters && point.y >= chapterY && point.y <= chapterY + 15
    }
    return true
  }

  private func target(_ touch: UITouch) -> Double {
    let x = (touch.location(in: self).x - 1.75) / max(1, bounds.width - 3.5)
    return (Double(max(0, min(1, x))) * total).rounded()
  }

  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    guard total > 0 else { return false }
    if thin { return hasChapters }
    onSeek?("begin", target(touch))
    return true
  }
  override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    if thin { return point(inside: touch.location(in: self), with: event) }
    onSeek?("move", target(touch))
    return true
  }
  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    if thin {
      guard let touch, point(inside: touch.location(in: self), with: event) else { return }
      let x = Double(touch.location(in: self).x / max(1, bounds.width))
      guard let chapter = chapters.first(where: { $0.value("end") >= x }),
            let start = chapter["from"] as? NSNumber else { return }
      let ms = min(total, max(0, start.doubleValue * 1000))
      onSeek?("begin", ms)
      onSeek?("commit", ms)
    } else {
      onSeek?("commit", touch.map(target) ?? current)
    }
  }
  override func cancelTracking(with event: UIEvent?) { onSeek?("cancel", position) }
  private func adjust(_ ms: Double) {
    guard total > 0 else { return }
    onSeek?("begin", current)
    onSeek?("commit", ms)
  }
  override func accessibilityIncrement() { adjust(min(total, current + 10000)) }
  override func accessibilityDecrement() { adjust(max(0, current - 10000)) }

  override func draw(_ rect: CGRect) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    thumb.isHidden = total <= 0
    glow.isHidden = thin || preview == nil || total <= 0
    markers.isHidden = total <= 0 || (chapters.isEmpty && trend.isEmpty && segments.isEmpty)
    guard total > 0, bounds.width > 0, bounds.height > 0 else { return }
    let width = bounds.width
    let y = trackY
    func ratio(_ time: Double) -> CGFloat {
      CGFloat(min(1, max(0, time / total))) * max(0, width - 3.5) + 1.75
    }
    func bar(_ end: CGFloat, _ color: UIColor) {
      color.setFill()
      UIBezierPath(roundedRect: CGRect(x: 0, y: y - 1.75, width: end + 1.75, height: 3.5), cornerRadius: 1.75).fill()
    }
    bar(width - 1.75, UIColor.white.withAlphaComponent(0.2))
    bar(ratio(buffered), accent.withAlphaComponent(0.4))
    let x = ratio(current)
    bar(x, accent)
    // Chapters and the trend are static while the playhead moves. Redraw
    // only on data, size or scale changes, including a fullscreen rotation.
    if !markers.isHidden && (markers.contents == nil || markers.bounds.size != bounds.size ||
                             markers.contentsScale != contentScaleFactor) {
      let format = UIGraphicsImageRendererFormat()
      format.scale = contentScaleFactor
      markers.frame = bounds
      markers.contentsScale = contentScaleFactor
      markers.contents = UIGraphicsImageRenderer(size: bounds.size, format: format).image {
        self.drawMarkers($0.cgContext, width: width, y: y)
      }.cgImage
    }
    drawThumb(x: x, y: y)
  }

  private func drawMarkers(_ ctx: CGContext, width: CGFloat, y: CGFloat) {
    for item in segments {
      let start = width * CGFloat(item.value("start"))
      let end = width * CGFloat(item.value("end"))
      ctx.setFillColor(item.color("color").cgColor)
      ctx.fill(CGRect(x: start, y: y - 1.75, width: max(0, end - start), height: 3.5))
    }
    if !chapters.isEmpty {
      let level = y - 16.75
      ctx.setFillColor(UIColor(piliARGB: 0x73757575).cgColor)
      ctx.fill(CGRect(x: 0, y: level, width: width, height: 15))
      var start: CGFloat = 0
      for chapter in chapters {
        let end = width * CGFloat(chapter.value("end"))
        let w = max(0, end - start)
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.5).cgColor)
        ctx.fill(CGRect(x: end, y: level, width: 2, height: 18.5))
        let title = chapter.string("title") as NSString
        let attributes: [NSAttributedString.Key: Any] = [
          .font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.white
        ]
        let size = title.size(withAttributes: attributes)
        if w > 0 && size.width > 0 {
          let scale = min(1, w / size.width)
          ctx.saveGState()
          ctx.translateBy(x: start + (w - size.width * scale) / 2, y: level + (15 - size.height * scale) / 2)
          ctx.scaleBy(x: scale, y: scale)
          title.draw(at: .zero, withAttributes: attributes)
          ctx.restoreGState()
        }
        start = end + 2
      }
    }
    if maxTrend > 0 && trend.count > 1 {
      let base = y - (chapters.isEmpty ? 1.75 : 16.75)
      let curve = UIBezierPath()
      func point(_ i: Int) -> CGPoint {
        CGPoint(x: CGFloat(i) * width / CGFloat(trend.count - 1), y: base - 12 * trend[i] / maxTrend)
      }
      var last = point(0)
      var tangent = CGPoint.zero
      curve.move(to: last)
      for i in 1..<trend.count {
        let current = point(i)
        let first = CGPoint(x: last.x + tangent.x, y: last.y + tangent.y)
        tangent = PlayerBarGeometry.trendTangent(previous: last, next: point(min(i + 1, trend.count - 1)))
        let second = CGPoint(x: current.x - tangent.x, y: current.y - tangent.y)
        curve.addCurve(to: current, controlPoint1: first, controlPoint2: second)
        last = current
      }
      curve.lineWidth = 1
      accent.setStroke()
      curve.stroke()
      curve.addLine(to: CGPoint(x: width, y: base))
      curve.addLine(to: CGPoint(x: 0, y: base))
      curve.close()
      accent.withAlphaComponent(0.4).setFill()
      curve.fill()
    }
  }

  private func drawThumb(x: CGFloat, y: CGFloat) {
    let radius: CGFloat = thin ? 2.5 : 7
    // Keep the entire thumb and 25 pt drag halo visible at both ends.
    // The render box clips draw(_:) to the track. Sublayers can overhang it.
    if !glow.isHidden {
      glow.fillColor = accent.withAlphaComponent(80.0 / 255).cgColor
      glow.path = UIBezierPath(ovalIn: CGRect(x: x - 25, y: y - 25, width: 50, height: 50)).cgPath
    }
    thumb.fillColor = accent.cgColor
    thumb.path = UIBezierPath(ovalIn: CGRect(x: x - radius, y: y - radius,
                                           width: radius * 2, height: radius * 2)).cgPath
  }
}
#endif
