#if os(iOS)
import CoreText
import UIKit

typealias PlayerMap = [String: Any]

extension Dictionary where Key == String, Value == Any {
  func value(_ name: String, _ fallback: Double = 0) -> Double {
    guard let number = self[name] as? NSNumber, number.doubleValue.isFinite else { return fallback }
    return number.doubleValue
  }
  func flag(_ name: String) -> Bool { self[name] as? Bool == true }
  func string(_ name: String) -> String { self[name] as? String ?? "" }
  func color(_ name: String, _ fallback: UIColor = .white) -> UIColor {
    guard let value = self[name] as? NSNumber else { return fallback }
    return UIColor(piliARGB: value.uint32Value)
  }
}

/// Obtain the same glyphs that were retained by Flutter's font subsetter.
/// No per-icon rasterization or image uploads across the platform channel.
enum PlayerIcons {
  private static let assets: [String: URL] = {
    let root = Bundle.main.privateFrameworksURL?.appendingPathComponent("App.framework/flutter_assets")
    let roots = [root, Bundle.main.resourceURL?.appendingPathComponent("flutter_assets")]
    for directory in roots.compactMap({ $0 }) {
      guard let data = try? Data(contentsOf: directory.appendingPathComponent("FontManifest.json")),
            let rows = try? JSONSerialization.jsonObject(with: data) as? [PlayerMap] else { continue }
      var paths = [String: URL]()
      for row in rows {
        guard let family = row["family"] as? String, let fonts = row["fonts"] as? [PlayerMap],
              let asset = fonts.first?["asset"] as? String else { continue }
        paths[family] = directory.appendingPathComponent(asset)
      }
      return paths
    }
    return [:]
  }()
  private static var faces = [String: CGFont]()

  static func font(_ name: String, size: CGFloat) -> UIFont? {
    if faces[name] == nil, let path = assets[name],
       let provider = CGDataProvider(url: path as CFURL), let face = CGFont(provider) {
      faces[name] = face
    }
    guard let face = faces[name] else { return nil }
    return CTFontCreateWithGraphicsFont(face, size, nil, nil) as UIFont
  }

  @discardableResult
  static func apply(_ glyph: PlayerMap, to label: UILabel) -> Bool {
    let size = CGFloat(glyph.value("size", 20))
    if let code = glyph["icon"] as? Int, let scalar = UnicodeScalar(code),
       let font = font(glyph.string("family"), size: size) {
      label.font = font
      label.text = String(scalar)
      return true
    }
    label.font = .systemFont(ofSize: 12)
    label.text = glyph.string("label")
    label.adjustsFontSizeToFitWidth = true
    label.minimumScaleFactor = 0.55
    return false
  }
}

final class PlayerButton: UIControl {
  let id: String
  let caption = UILabel()
  private let hint = UILabel()
  private let progress = CAShapeLayer()
  private let action: (String, String) -> Void
  private var hold: UILongPressGestureRecognizer?
  private var pressed = false
  private(set) var itemWidth: CGFloat = 0
  private(set) var loadedIcon = false
  private let item: PlayerMap

  init(_ item: PlayerMap, action: @escaping (String, String) -> Void) {
    id = item.string("id")
    self.action = action
    self.item = item
    super.init(frame: .zero)
    accessibilityIdentifier = "player." + id
    isAccessibilityElement = true
    accessibilityLabel = item.string("label")
    accessibilityTraits = .button
    isEnabled = item["enabled"] as? Bool != false
    if item.flag("selected") { accessibilityTraits.insert(.selected) }
    if !isEnabled { accessibilityTraits.insert(.notEnabled) }
    caption.textAlignment = .center
    caption.textColor = item.color("color")
    caption.adjustsFontSizeToFitWidth = true
    caption.minimumScaleFactor = 0.65
    if item["icon"] != nil {
      loadedIcon = PlayerIcons.apply(item, to: caption)
    } else {
      let size = CGFloat(item.value("size", 13))
      caption.font = id == "time" ? .monospacedDigitSystemFont(ofSize: size, weight: .regular) :
        .systemFont(ofSize: size)
      caption.text = item.string("text")
    }
    itemWidth = CGFloat(item.value("width"))
    if itemWidth <= 0 { itemWidth = ceil(caption.intrinsicContentSize.width) + item.value("padding", 16) }
    addSubview(caption)
    if !item.string("hint").isEmpty {
      hint.text = item.string("hint")
      hint.font = .systemFont(ofSize: 10.5)
      hint.textColor = .white
      addSubview(hint)
    }
    addTarget(self, action: #selector(tap), for: .touchUpInside)
    if id == "like" && item.flag("long") {
      removeTarget(self, action: #selector(tap), for: .touchUpInside)
      addTarget(self, action: #selector(tripleDown), for: .touchDown)
      addTarget(self, action: #selector(tripleUp), for: .touchUpInside)
      addTarget(self, action: #selector(tripleCancel), for: [.touchCancel, .touchUpOutside])
    } else if item.flag("long") {
      let hold = UILongPressGestureRecognizer(target: self, action: #selector(holding(_:)))
      hold.minimumPressDuration = item.value("hold", 0.5)
      addGestureRecognizer(hold)
      self.hold = hold
    }
    alpha = isEnabled ? 1 : 0.38
  }
  required init?(coder: NSCoder) { nil }
  override var isHighlighted: Bool {
    didSet { if isEnabled { alpha = isHighlighted ? 0.55 : 1 } }
  }
  override func layoutSubviews() {
    super.layoutSubviews()
    caption.frame = bounds
    hint.frame = CGRect(x: bounds.width - 10.5, y: 0, width: 44, height: 13)
    progress.frame = bounds
    progress.path = UIBezierPath(ovalIn: bounds.insetBy(dx: max(0, (bounds.width - 30) / 2),
                                                        dy: max(0, (bounds.height - 30) / 2))).cgPath
  }
  @objc private func tripleDown() { pressed = true; action(id, "hold") }
  @objc private func tripleUp() {
    if pressed { pressed = false; action(id, "release") }
  }
  @objc private func tripleCancel() {
    if pressed { pressed = false; action(id, "cancel") }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil && id == "like" { tripleCancel() }
  }

  @objc private func tap() { if !pressed && isEnabled { action(id, "tap") } }
  @objc private func holding(_ recognizer: UILongPressGestureRecognizer) {
    switch recognizer.state {
    case .began:
      pressed = true
      action(id, "hold")
    case .ended, .cancelled, .failed:
      guard pressed else { return }
      pressed = false
      action(id, recognizer.state == .ended && bounds.contains(recognizer.location(in: self)) ? "release" : "cancel")
    default: break
    }
  }

  func triple(_ start: Bool, tint: UIColor) {
    progress.removeAllAnimations()
    progress.removeFromSuperlayer()
    guard start else { return }
    progress.strokeColor = tint.cgColor
    progress.fillColor = UIColor.clear.cgColor
    progress.lineWidth = 2
    layer.addSublayer(progress)
    let animation = CABasicAnimation(keyPath: "strokeEnd")
    animation.fromValue = 0
    animation.toValue = 1
    animation.beginTime = CACurrentMediaTime() + 0.2
    animation.fillMode = .backwards
    animation.duration = 1.2
    progress.add(animation, forKey: "triple")
  }
}

final class PlayerBar: UIView {
  private let leading = UIView()
  private let trailing = UIView()
  private let titleBox = UIView()
  private let title = UILabel()
  private let repeatTitle = UILabel()
  private let subline = UILabel()
  private let subtitleAction = UIButton(type: .custom)
  private var subtitleHandler: (() -> Void)?
  @objc private func openSubtitleAction() { subtitleHandler?() }
  private var last = NSDictionary()
  private var leadingWidth: CGFloat = 0
  private var trailingWidth: CGFloat = 0
  private var layoutKey = CGSize.zero
  private var titlePadding: CGFloat = 10
  private var titleMotion = false

  func setTitleMotion(_ enabled: Bool) {
    guard titleMotion != enabled else { return }
    titleMotion = enabled
    layoutKey = .zero
    setNeedsLayout()
  }
  private(set) var buttons = [String: PlayerButton]()

  init() {
    super.init(frame: .zero)
    addSubview(leading)
    addSubview(trailing)
    addSubview(titleBox)
    titleBox.clipsToBounds = true
    for label in [title, repeatTitle, subline] {
      label.textColor = .white
      titleBox.addSubview(label)
    }
    title.font = .systemFont(ofSize: 16)
    repeatTitle.font = title.font
    repeatTitle.isAccessibilityElement = false
    subline.font = .systemFont(ofSize: 11)
    subtitleAction.addTarget(self, action: #selector(openSubtitleAction), for: .touchUpInside)
    titleBox.addSubview(subtitleAction)
  }
  required init?(coder: NSCoder) { nil }

  func configure(_ value: PlayerMap, action: @escaping (String, String) -> Void) {
    guard !last.isEqual(to: value) else { return }
    last = value as NSDictionary
    buttons.values.forEach { $0.removeFromSuperview() }
    buttons.removeAll()
    let live = value.flag("live")
    let liveBottom = value.flag("liveBottom")
    titlePadding = live || value.flag("portrait") ? 0 : 10
    func place(_ key: String, in side: UIView) -> CGFloat {
      var x: CGFloat = 0
      var beforeActions = live && key == "right"
      for raw in value[key] as? [PlayerMap] ?? [] {
        let button = PlayerButton(raw, action: action)
        if beforeActions && button.id != "clock" {
          x += 10
          beforeActions = false
        }
        if liveBottom && button.id == "dmToggle" { x += 3 }
        let small = live || (liveBottom && !["playOrPause", "qa", "fit"].contains(button.id))
        let h: CGFloat = small ? 30 : 34
        button.frame = CGRect(x: x, y: (34 - h) / 2, width: button.itemWidth, height: h)
        side.addSubview(button)
        buttons[button.id] = button
        x += button.itemWidth
      }
      return x
    }
    leadingWidth = place("left", in: leading)
    trailingWidth = place("right", in: trailing)
    title.font = .systemFont(ofSize: live ? 15 : 16)
    repeatTitle.font = title.font
    subline.font = .systemFont(ofSize: live ? 12 : 11)
    let key = value.string("subtitleAction")
    subtitleAction.isHidden = key.isEmpty
    subtitleHandler = { action(key, "tap") }
    subtitleAction.accessibilityLabel = value.string("subtitle")
    title.text = value.string("title")
    subline.text = value.string("subtitle")
    layoutKey = .zero
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard layoutKey != bounds.size else { return }
    layoutKey = bounds.size
    let hasTitle = title.text?.isEmpty == false
    let layout = PlayerBarGeometry(available: bounds.width, leading: leadingWidth,
                                   trailing: trailingWidth, titled: hasTitle)
    let scale = layout.scale
    func position(_ view: UIView, _ x: CGFloat, _ w: CGFloat) {
      view.bounds = CGRect(x: 0, y: 0, width: w, height: 34)
      view.center = CGPoint(x: x + w * scale / 2, y: bounds.midY)
      view.transform = CGAffineTransform(scaleX: scale, y: scale)
    }
    position(leading, 0, leadingWidth)
    position(trailing, layout.right, trailingWidth)
    titleBox.frame = CGRect(x: leadingWidth * scale, y: 0, width: max(0, layout.title - titlePadding), height: bounds.height)
    let extra = subline.text?.isEmpty == false
    title.layer.removeAllAnimations()
    repeatTitle.layer.removeAllAnimations()
    repeatTitle.isHidden = true
    let textWidth = ceil(title.intrinsicContentSize.width)
    title.frame = CGRect(x: 0, y: extra ? 0 : (titleBox.bounds.height - 21) / 2, width: max(0, textWidth), height: 21)
    subline.frame = CGRect(x: 0, y: 21, width: titleBox.bounds.width, height: 13)
    subtitleAction.frame = subline.frame
    if titleMotion && hasTitle && titleBox.bounds.width > 0 && textWidth > titleBox.bounds.width &&
        !UIAccessibility.isReduceMotionEnabled {
      let motion = CABasicAnimation(keyPath: "transform.translation.x")
      motion.fromValue = 0
      motion.toValue = -(textWidth + 30)
      motion.duration = Double(textWidth + 30) / 30
      motion.repeatCount = .infinity
      motion.timingFunction = .init(name: .linear)
      repeatTitle.text = title.text
      repeatTitle.frame = title.frame.offsetBy(dx: textWidth + 30, dy: 0)
      repeatTitle.isHidden = false
      title.layer.add(motion, forKey: "scroll")
      repeatTitle.layer.add(motion, forKey: "scroll")
    }
  }
}
#endif
