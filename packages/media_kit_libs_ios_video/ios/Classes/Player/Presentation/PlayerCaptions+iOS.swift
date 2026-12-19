#if os(iOS)
import UIKit

/// External cues are already translated and merged by Dart. Embedded mpv
/// subtitles arrive on their own clock and have sub-delay applied by mpv.
final class PlayerCaptions: UIView {
  private let label = UILabel()
  private var cues = SubtitleTimeline()
  private var external = false
  private var enabled = false
  private var style = [String: Any]()
  private var last: String?
  private var bottom: CGFloat = 0
  private var margin: CGFloat = 0
  private var dragStart: CGFloat = 0
  var embedded = ""
  var onPadding: ((Double) -> Void)?
  var onFrame: ((CGRect?) -> Void)?
  private var reported: CGRect?
  var hasText: Bool { last?.isEmpty == false }
  var draggable = false
  var textFrame: CGRect { label.frame }

  init() {
    super.init(frame: .zero)
    isUserInteractionEnabled = false
    label.isAccessibilityElement = true
    label.numberOfLines = 0
    label.textAlignment = .center
    addSubview(label)
  }
  required init?(coder: NSCoder) { nil }

  func configure(_ method: String, _ args: [String: Any]) {
    if method == "cues" {
      external = args["external"] as? Bool == true
      let delay = cues.delay
      cues = SubtitleTimeline(args["cues"] as? [[Any]] ?? [])
      cues.delay = delay
    } else {
      style = args
      enabled = args["visible"] as? Bool == true
      draggable = args["drag"] as? Bool == true
      cues.delay = (args["delay"] as? NSNumber)?.doubleValue ?? 0
      bottom = CGFloat((args["bottom"] as? NSNumber)?.doubleValue ?? 0)
      margin = CGFloat((args["margin"] as? NSNumber)?.doubleValue ?? 0)
      setNeedsLayout()
    }
    last = nil
    label.attributedText = nil
  }

  func update(at time: Double) -> Double? {
    let match = cues.lookup(time)
    let text: String? = enabled ? (external ? match.text : embedded) : nil
    if last != text {
      last = text
      if let text, !text.isEmpty {
        let size = CGFloat((style["font"] as? NSNumber)?.doubleValue ?? 16)
        let font = UIFont.playerFont(size, weight: style["weight"] as? Int ?? 3)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.minimumLineHeight = 1.5 * size
        paragraph.maximumLineHeight = paragraph.minimumLineHeight
        var attributes: [NSAttributedString.Key: Any] = [
          .font: font, .foregroundColor: UIColor.white, .kern: 0.1, .paragraphStyle: paragraph
        ]
        if let color = style["background"] as? NSNumber, color.uint32Value != 0 {
          attributes[.backgroundColor] = UIColor(piliARGB: color.uint32Value)
        } else if let stroke = style["stroke"] as? NSNumber {
          attributes[.strokeColor] = UIColor.black
          attributes[.strokeWidth] = -CGFloat(stroke.doubleValue) * 100 / max(1, size)
        }
        label.attributedText = NSAttributedString(string: text, attributes: attributes)
      } else { label.attributedText = nil }
      setNeedsLayout()
    }
    return enabled && external ? match.next : nil
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let available = max(1, bounds.width - margin * 2)
    let size = label.sizeThatFits(CGSize(width: available, height: .greatestFiniteMagnitude))
    let width = min(available, ceil(size.width))
    label.frame = CGRect(x: (bounds.width - width) / 2, y: bounds.height - bottom - ceil(size.height),
                         width: width, height: ceil(size.height))
    let frame = draggable && hasText ? label.frame : nil
    if reported != frame { reported = frame; onFrame?(frame) }
  }

  func beginDrag(_ point: CGPoint) -> Bool {
    guard draggable && hasText && label.frame.contains(point) else { return false }
    dragStart = bottom
    return true
  }

  func drag(_ dy: CGFloat) {
    bottom = max(0, min(200, dragStart - dy))
    setNeedsLayout()
  }

  func endDrag(cancelled: Bool) {
    if cancelled { bottom = dragStart; setNeedsLayout() }
    else { onPadding?(Double(bottom)) }
  }
}
#endif
