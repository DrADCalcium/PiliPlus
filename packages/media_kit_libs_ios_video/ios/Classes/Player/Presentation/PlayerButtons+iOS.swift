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

  private static let customFace: CGFont? = {
    guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
          let provider = CGDataProvider(url: support.appendingPathComponent("customFont.otf") as CFURL) else { return nil }
    return CGFont(provider)
  }()

  static func textFont(_ fields: PlayerMap, size: CGFloat) -> UIFont {
    let family = fields.string("textFamily")
    if family == "@custom", let face = customFace {
      return CTFontCreateWithGraphicsFont(face, size, nil, nil) as UIFont
    }
    if !family.isEmpty, !family.hasPrefix(".SF"), let font = UIFont(name: family, size: size) { return font }
    return .playerFont(size, weight: fields["textWeight"] as? Int ?? 3)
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
  private weak var tooltip: PlayerTooltip?
  private var pressed = false
  private(set) var itemWidth: CGFloat = 0
  private(set) var loadedIcon = false
  private var item = PlayerMap()
  var selectedAction: Bool { item.flag("selected") }
  private var tripleMotion: PlayerTransition?
  private var ink: PlayerInk?
  private(set) var playGlyph: PlayerPlayGlyph?

  init(_ item: PlayerMap, tooltip: PlayerTooltip? = nil, action: @escaping (String, String) -> Void) {
    id = item.string("id")
    self.action = action
    super.init(frame: .zero)
    accessibilityIdentifier = "player." + id
    isAccessibilityElement = true
    caption.textAlignment = .center
    caption.adjustsFontSizeToFitWidth = true
    caption.minimumScaleFactor = 0.65
    addSubview(caption)
    hint.font = .systemFont(ofSize: 10.5)
    hint.textColor = .white
    addSubview(hint)
    if id == "playOrPause" {
      let glyph = PlayerPlayGlyph()
      playGlyph = glyph
      addSubview(glyph)
    }
    if id == "like" && item.flag("long") {
      addTarget(self, action: #selector(tripleDown), for: .touchDown)
      addTarget(self, action: #selector(tripleUp), for: .touchUpInside)
      addTarget(self, action: #selector(cancelTriple), for: [.touchCancel, .touchUpOutside])
    } else {
      addTarget(self, action: #selector(tap), for: .touchUpInside)
      if item.flag("long") {
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(holding(_:)))
        addGestureRecognizer(hold)
        self.hold = hold
      } else if let tooltip, !["playOrPause", "time", "clock"].contains(id) {
        self.tooltip = tooltip
        let press = UILongPressGestureRecognizer(target: self, action: #selector(tooltipGesture(_:)))
        press.minimumPressDuration = 0.5
        press.allowableMovement = 18
        addGestureRecognizer(press)
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(tooltipGesture(_:))))
      }
    }
    configure(item)
  }
  required init?(coder: NSCoder) { nil }

  func accepts(_ value: PlayerMap) -> Bool { item.flag("long") == value.flag("long") }

  func configure(_ value: PlayerMap) {
    guard !(item as NSDictionary).isEqual(to: value) else { return }
    if item.string("label") != value.string("label") { tooltip?.dismiss(from: self) }
    item = value
    hold?.minimumPressDuration = item.value("hold", 0.5)
    accessibilityLabel = item.string("label")
    isUserInteractionEnabled = id != "time" && id != "clock"
    accessibilityTraits = isUserInteractionEnabled ? .button : .staticText
    isEnabled = item["enabled"] as? Bool != false
    if item.flag("selected") { accessibilityTraits.insert(.selected) }
    if !isEnabled { accessibilityTraits.insert(.notEnabled) }
    caption.textColor = item.color("color")
    loadedIcon = false
    if let glyph = playGlyph, let playing = item["playing"] as? Bool {
      caption.isHidden = true
      glyph.isHidden = false
      glyph.setPlaying(playing, animated: window != nil)
      loadedIcon = true
    } else {
      playGlyph?.isHidden = true
      caption.isHidden = false
      if item["icon"] != nil {
        loadedIcon = PlayerIcons.apply(item, to: caption)
      } else {
        let size = CGFloat(item.value("size", 13))
        caption.font = id == "time" ? .monospacedSystemFont(ofSize: size, weight: .regular) :
          PlayerIcons.textFont(item, size: size)
        caption.text = item.string("text")
      }
    }
    itemWidth = CGFloat(item.value("width"))
    if itemWidth <= 0 { itemWidth = ceil(caption.intrinsicContentSize.width) + CGFloat(item.value("padding", 16)) }
    hint.text = item.string("hint")
    hint.isHidden = item.string("hint").isEmpty
    alpha = isEnabled ? 1 : 0.38
    setNeedsLayout()
  }

  func setClock(_ text: NSAttributedString) {
    caption.attributedText = text
    accessibilityLabel = text.string
    itemWidth = ceil(text.size().width)
  }

  override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
    guard super.beginTracking(touch, with: event) else { return false }
    if !item.flag("plain") && !["playOrPause", "clock", "time", "lock", "screenshot"].contains(id) {
      if ink == nil { ink = PlayerInk() }
      ink?.begin(in: self, at: touch.location(in: self))
    }
    return true
  }

  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    ink?.end()
    super.endTracking(touch, with: event)
  }

  override func cancelTracking(with event: UIEvent?) {
    ink?.end()
    super.cancelTracking(with: event)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    caption.frame = bounds
    playGlyph?.center = CGPoint(x: bounds.midX, y: bounds.midY)
    hint.frame = CGRect(x: bounds.width - 10.5, y: 0, width: 44, height: 13)
    if ["like", "coin", "favorite"].contains(id) {
      progress.frame = bounds
      progress.path = UIBezierPath(arcCenter: CGPoint(x: bounds.midX, y: bounds.midY), radius: 14,
        startAngle: -.pi / 2, endAngle: -2.5 * .pi, clockwise: false).cgPath
    }
  }
  @objc private func tripleDown() { pressed = true; action(id, "hold") }
  @objc private func tripleUp() {
    if pressed { pressed = false; action(id, "release") }
  }
  @objc func cancelTriple() {
    if pressed { pressed = false; action(id, "cancel") }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil {
      tooltip?.dismiss(from: self)
      if id == "like" { cancelTriple() }
    }
  }

  @objc private func tooltipGesture(_ gesture: UIGestureRecognizer) {
    updateTooltip(gesture.state, hover: gesture is UIHoverGestureRecognizer)
  }

  func updateTooltip(_ state: UIGestureRecognizer.State, hover: Bool) {
    switch state {
    case .began:
      if isEnabled { tooltip?.show(self) }
    case .ended: tooltip?.scheduleDismissal(self, hover: hover)
    case .cancelled: tooltip?.dismiss(from: self)
    default: break
    }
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
    let now = layer.convertTime(CACurrentMediaTime(), from: nil)
    let current = tripleMotion?.progress(at: now) ?? 0
    progress.removeAnimation(forKey: "triple")
    tripleMotion = nil
    if !start && (current <= 0 || current >= 1) {
      progress.removeFromSuperlayer()
      return
    }
    let transition = PlayerTransition(from: start && current >= 1 ? 0 : current,
      to: start ? 1 : 0, now: now, fullDuration: start ? PlayerMotion.triple : PlayerMotion.tripleReverse,
      delay: start ? PlayerMotion.hold : 0)
    tripleMotion = transition
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    progress.strokeColor = tint.cgColor
    progress.fillColor = UIColor.clear.cgColor
    progress.lineWidth = 2
    progress.strokeEnd = 0
    if progress.superlayer == nil { layer.addSublayer(progress) }
    let animation = CAKeyframeAnimation(keyPath: "strokeEnd")
    animation.values = (0...60).map { index -> NSNumber in
      let t = transition.from + (transition.to - transition.from) * Double(index) / 60
      return NSNumber(value: PlayerMotion.easeInOut(t))
    }
    animation.beginTime = transition.start
    animation.fillMode = .backwards
    animation.duration = transition.duration
    progress.add(animation, forKey: "triple")
    CATransaction.commit()
  }
}

final class PlayerBar: UIView {
  weak var tooltip: PlayerTooltip?
  private let leading = UIView()
  private let trailing = UIView()
  private let titleBox = UIView()
  private let title = UILabel()
  private let repeatTitle = UILabel()
  private var details = [UILabel]()
  private var actionIndex: Int?
  private var marqueeStart: CFTimeInterval?
  private let subtitleAction = UIButton(type: .custom)
  private var subtitleHandler: (() -> Void)?
  @objc private func openSubtitleAction() { subtitleHandler?() }
  private var last = NSDictionary()
  private var leadingWidth: CGFloat = 0
  private var trailingWidth: CGFloat = 0
  private var layoutKey = CGSize.zero
  private var titlePadding: CGFloat = 10
  private var titleMotion = false
  private var metrics = PlayerTitleMetrics(live: false, titleSize: 16, detailSize: 11)
  var textHeight: CGFloat {
    let heading = title.text?.isEmpty == false ? metrics.title : 0
    return heading + (details.isEmpty ? 0 : metrics.detail + metrics.gap)
  }

  func updateClock(_ time: String, battery: String?) {
    guard let button = buttons["clock"] else { return }
    let font = button.caption.font ?? UIFont.systemFont(ofSize: 13)
    let text = NSMutableAttributedString(string: "", attributes: [.font: font])
    if let battery {
      text.append(NSAttributedString(string: battery, attributes: [.font: font]))
      let space = (" " as NSString).size(withAttributes: [.font: font]).width
      text.append(NSAttributedString(string: " ", attributes: [.font: font, .kern: 10 - space]))
    }
    text.append(NSAttributedString(string: time, attributes: [.font: font]))
    let before = button.itemWidth
    button.setClock(text)
    let delta = button.itemWidth - before
    guard delta != 0 else { return }
    for item in buttons.values where item.superview === trailing && item.frame.minX > button.frame.minX {
      item.frame.origin.x += delta
    }
    button.frame.size.width = button.itemWidth
    trailingWidth += delta
    layoutKey = .zero
    setNeedsLayout()
  }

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
    for label in [title, repeatTitle] {
      label.textColor = .white
      titleBox.addSubview(label)
    }
    title.font = .systemFont(ofSize: 16)
    repeatTitle.font = title.font
    repeatTitle.isAccessibilityElement = false
    subtitleAction.addTarget(self, action: #selector(openSubtitleAction), for: .touchUpInside)
    titleBox.addSubview(subtitleAction)
  }
  required init?(coder: NSCoder) { nil }

  func configure(_ value: PlayerMap, action: @escaping (String, String) -> Void) {
    guard !last.isEqual(to: value) else { return }
    last = value as NSDictionary
    var previous = buttons
    buttons.removeAll(keepingCapacity: true)
    let oldWidths = (leadingWidth, trailingWidth, titlePadding)
    let live = value.flag("live")
    let liveBottom = value.flag("liveBottom")
    titlePadding = live || value.flag("portrait") ? 0 : 10
    func place(_ key: String, in side: UIView) -> CGFloat {
      var x: CGFloat = 0
      var beforeActions = live && key == "right"
      for var raw in value[key] as? [PlayerMap] ?? [] {
        let id = raw.string("id")
        if raw["text"] != nil && id != "time" {
          raw["textFamily"] = value.string("textFamily")
          raw["textWeight"] = value["textWeight"]
          raw["size"] = value["textSize"] ?? raw["size"]
        }
        let transport = value.flag("transport")
        if (transport && ["pre", "next", "episode", "dmChart", "viewPoints", "fullscreen"].contains(id))
            || live && id != "liveMore" || liveBottom && raw["icon"] != nil {
          raw["plain"] = true
        }
        let button: PlayerButton
        if let existing = previous[raw.string("id")], existing.accepts(raw) {
          previous.removeValue(forKey: existing.id)
          existing.configure(raw)
          button = existing
        } else {
          button = PlayerButton(raw, tooltip: tooltip, action: action)
        }
        if beforeActions && button.id != "clock" {
          x += 10
          beforeActions = false
        }
        if liveBottom && button.id == "dmToggle" { x += 3 }
        let small = live || ((liveBottom || transport) && button.id != "playOrPause" && raw["icon"] != nil)
        let h: CGFloat = small ? 30 : 34
        button.frame = CGRect(x: x, y: (34 - h) / 2, width: button.itemWidth, height: h)
        if button.superview !== side { side.addSubview(button) }
        buttons[button.id] = button
        x += button.itemWidth
      }
      return x
    }
    leadingWidth = place("left", in: leading)
    trailingWidth = place("right", in: trailing)
    previous.values.forEach { $0.removeFromSuperview() }
    let titleFont = PlayerIcons.textFont(value, size: CGFloat(value.value("titleSize", live ? 15 : 16)))
    let detailFont = PlayerIcons.textFont(value, size: CGFloat(value.value("subtitleSize", live ? 12 : 11)))
    let text = value.string("title")
    let subtitle = value.string("subtitle")
    let parts = value["liveDetails"] as? [String] ?? (subtitle.isEmpty ? [] : [subtitle])
    let nextMetrics = PlayerTitleMetrics(live: live, titleSize: titleFont.pointSize, detailSize: detailFont.pointSize,
                                         lineHeight: CGFloat(value.value("lineHeight", 1.43)))
    let changed = title.text != text || title.font != titleFont
    let needsLayout = changed || oldWidths != (leadingWidth, trailingWidth, titlePadding)
      || metrics != nextMetrics || parts.isEmpty != details.isEmpty
    metrics = nextMetrics
    if changed { marqueeStart = nil }
    title.font = titleFont
    repeatTitle.font = title.font
    title.text = text
    while details.count > parts.count { details.removeLast().removeFromSuperview() }
    while details.count < parts.count {
      let label = UILabel()
      label.textColor = .white
      titleBox.insertSubview(label, belowSubview: subtitleAction)
      details.append(label)
    }
    let key = value.string("subtitleAction")
    actionIndex = key.isEmpty ? nil : value["subtitleIndex"] as? Int
    subtitleAction.isHidden = true
    subtitleAction.accessibilityLabel = nil
    subtitleHandler = { action(key, "tap") }
    for (index, label) in details.enumerated() {
      label.text = parts[index]
      label.font = detailFont
      label.isAccessibilityElement = actionIndex != index
    }
    if needsLayout {
      layoutKey = .zero
      setNeedsLayout()
    } else {
      // Audience counts change more often than the title. Preserve its ticker.
      layoutDetails()
    }
  }

  private func layoutDetails() {
    let y = (titleBox.bounds.height + textHeight) / 2 - metrics.detail
    var x: CGFloat = 0
    for (index, label) in details.enumerated() {
      let width = max(0, min(titleBox.bounds.width - x, ceil(label.intrinsicContentSize.width)))
      label.frame = CGRect(x: x, y: y, width: width, height: metrics.detail)
      if index == actionIndex {
        subtitleAction.frame = label.frame
        subtitleAction.isHidden = width == 0
        subtitleAction.accessibilityLabel = label.text
      }
      x += width + 10
    }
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
    title.layer.removeAnimation(forKey: "scroll")
    repeatTitle.layer.removeAnimation(forKey: "scroll")
    repeatTitle.isHidden = true
    let textWidth = ceil(title.intrinsicContentSize.width)
    let top = (titleBox.bounds.height - textHeight) / 2
    title.frame = CGRect(x: 0, y: top, width: max(0, textWidth), height: metrics.title)
    layoutDetails()
    guard hasTitle, titleBox.bounds.width > 0, textWidth > titleBox.bounds.width,
          !UIAccessibility.isReduceMotionEnabled else {
      marqueeStart = nil
      return
    }
    // Flutter mutes the ticker with the bars hidden, but the elapsed
    // time still advances. No ticking or implicit motion while offstage.
    let now = title.layer.convertTime(CACurrentMediaTime(), from: nil)
    let start = marqueeStart ?? now
    let period = Double(textWidth + 30) / 30
    if !titleMotion {
      title.frame.origin.x = -CGFloat((now - start).truncatingRemainder(dividingBy: period) * 30)
    }
    repeatTitle.text = title.text
    repeatTitle.frame = title.frame.offsetBy(dx: textWidth + 30, dy: 0)
    repeatTitle.isHidden = false
    guard titleMotion else { return }
    marqueeStart = start
    let motion = CABasicAnimation(keyPath: "transform.translation.x")
    motion.fromValue = 0
    motion.toValue = -(textWidth + 30)
    motion.duration = period
    motion.beginTime = start
    motion.repeatCount = .infinity
    motion.timingFunction = .init(name: .linear)
    title.layer.add(motion, forKey: "scroll")
    repeatTitle.layer.add(motion, forKey: "scroll")
  }

  #if targetEnvironment(simulator)
  var titleSample: PlayerMap {
    layoutIfNeeded()
    let gaps = zip(details, details.dropFirst()).map { Double($1.frame.minX - $0.frame.maxX) }
    let target = details.firstIndex { $0.frame == subtitleAction.frame && !subtitleAction.isHidden }
    return ["height": Double(textHeight), "gaps": gaps,
            "target": target ?? -1, "epoch": marqueeStart ?? 0,
            "scrolling": title.layer.animation(forKey: "scroll") != nil]
  }
  #endif
}
#endif
