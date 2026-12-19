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
  var thin = false { didSet { if thin != oldValue { setNeedsDisplay() } } }
  var accent = UIColor.white
  private var segments = [PlayerMap]()
  private var chapters = [PlayerMap]()
  private var trend = [CGFloat]()
  private var maxTrend: CGFloat = 0

  init() {
    super.init(frame: .zero)
    backgroundColor = .clear
    isOpaque = false
    isAccessibilityElement = true
    accessibilityIdentifier = "player.progress"
    accessibilityLabel = "播放进度"
    accessibilityTraits = .adjustable
  }

  required init?(coder: NSCoder) { nil }

  func configure(_ state: PlayerMap) {
    accent = state.color("accent")
    segments = state["segments"] as? [PlayerMap] ?? []
    chapters = state["chapters"] as? [PlayerMap] ?? []
    trend = (state["trend"] as? [NSNumber] ?? []).map { CGFloat($0.doubleValue) }
    maxTrend = trend.max() ?? 0
    setNeedsDisplay()
  }

  func progress(_ ms: Double, total: Double, buffered: Double) {
    guard total != self.total || position != ms || buffered != self.buffered else { return }
    self.total = total
    self.buffered = buffered
    position = ms
    accessibilityValue = PlayerTime.format(current) + " / " + PlayerTime.format(total)
    if !isHidden { setNeedsDisplay() }
  }

  func show(_ ms: Double?) {
    preview = ms
    setNeedsDisplay()
  }

  private func target(_ touch: UITouch) -> Double {
    let x = touch.location(in: self).x / max(1, bounds.width)
    return (Double(max(0, min(1, x))) * total).rounded()
  }

  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    guard total > 0, !thin else { return false }
    onSeek?("begin", target(touch))
    return true
  }
  override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    onSeek?("move", target(touch))
    return true
  }
  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    onSeek?("commit", touch.map(target) ?? current)
  }
  override func cancelTracking(with event: UIEvent?) { onSeek?("cancel", position) }
  override func accessibilityIncrement() { onSeek?("commit", min(total, current + 10000)) }
  override func accessibilityDecrement() { onSeek?("commit", max(0, current - 10000)) }

  override func draw(_ rect: CGRect) {
    guard let ctx = UIGraphicsGetCurrentContext(), total > 0 else { return }
    let width = bounds.width
    let y = bounds.height - (thin ? 2.5 : 7)
    func ratio(_ time: Double) -> CGFloat { CGFloat(min(1, max(0, time / total))) * width }
    func bar(_ end: CGFloat, _ color: UIColor) {
      color.setFill()
      UIBezierPath(roundedRect: CGRect(x: 0, y: y - 1.75, width: end, height: 3.5), cornerRadius: 1.75).fill()
    }
    bar(width, UIColor.white.withAlphaComponent(0.2))
    bar(ratio(buffered), accent.withAlphaComponent(0.4))
    let x = ratio(current)
    bar(x, accent)
    for item in segments {
      let start = width * CGFloat(item.value("start"))
      let end = width * CGFloat(item.value("end"))
      ctx.setFillColor(item.color("color").cgColor)
      ctx.fill(CGRect(x: start, y: y - 1.75, width: max(0, end - start), height: 3.5))
    }
    if !chapters.isEmpty {
      let level = y - 16.75
      ctx.setFillColor(UIColor.gray.withAlphaComponent(0.45).cgColor)
      ctx.fill(CGRect(x: 0, y: level, width: width, height: 15))
      var start: CGFloat = 0
      for chapter in chapters {
        let end = width * CGFloat(chapter.value("end"))
        let w = max(0, end - start - 4)
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.5).cgColor)
        ctx.fill(CGRect(x: end - 1, y: level, width: 1, height: 15))
        if w > 8 {
          let style = NSMutableParagraphStyle()
          style.alignment = .center
          style.lineBreakMode = .byTruncatingTail
          (chapter.string("title") as NSString).draw(
            in: CGRect(x: start + 2, y: level + 1, width: w, height: 14),
            withAttributes: [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.white,
                             .paragraphStyle: style])
        }
        start = end
      }
    }
    if maxTrend > 0 && trend.count > 1 {
      let base = y - (chapters.isEmpty ? 1.75 : 16.75)
      let curve = UIBezierPath()
      var last = CGPoint(x: 0, y: base - 12 * trend[0] / maxTrend)
      curve.move(to: last)
      for i in 1..<trend.count {
        let next = CGPoint(x: CGFloat(i) * width / CGFloat(trend.count - 1), y: base - 12 * trend[i] / maxTrend)
        let mid = (last.x + next.x) / 2
        curve.addCurve(to: next, controlPoint1: CGPoint(x: mid, y: last.y),
                       controlPoint2: CGPoint(x: mid, y: next.y))
        last = next
      }
      accent.setStroke()
      curve.stroke()
      curve.addLine(to: CGPoint(x: width, y: base))
      curve.addLine(to: CGPoint(x: 0, y: base))
      curve.close()
      accent.withAlphaComponent(0.4).setFill()
      curve.fill()
    }
    let radius: CGFloat = thin ? 2.5 : 7
    if !thin && preview != nil {
      ctx.setFillColor(accent.withAlphaComponent(80.0 / 255).cgColor)
      ctx.fillEllipse(in: CGRect(x: x - 25, y: y - 25, width: 50, height: 50))
    }
    ctx.setFillColor(accent.cgColor)
    ctx.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
  }
}
#endif
