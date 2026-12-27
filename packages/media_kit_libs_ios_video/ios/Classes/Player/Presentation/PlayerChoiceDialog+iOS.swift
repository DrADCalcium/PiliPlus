#if os(iOS)
import Flutter
import UIKit

/// Dialog routes have fixed actions and a scrollable body, independent of
/// the bottom/side sheet. Only the originating menu can commit a choice.
final class PlayerChoiceDialog: PlayerModal {
  enum Kind: String { case tracks, radio, diagnostics, gain }
  private let kind: Kind
  private let options: PlayerMap
  private let rows: [PlayerMap]
  private let update: (PlayerMap) -> Void
  private var finish: FlutterResult?
  private let card = UIView()
  private let heading = UILabel()
  private let body = UIScrollView()
  private var items = [UIControl]()
  private var notes = [Int: UILabel]()
  private var actions = [UIButton]()
  private var slider: PlayerSlider?
  private let reading = UILabel()
  private var theme: PlayerMap { options["theme"] as? PlayerMap ?? [:] }
  private var accent: UIColor { options.color("accent", .systemBlue) }
  private var foreground: UIColor { options.color("foreground", .label) }
  private var outline: UIColor { theme.color("outline", .secondaryLabel) }

  init(kind: Kind, options: PlayerMap, update: @escaping (PlayerMap) -> Void, finish: @escaping FlutterResult) {
    self.kind = kind
    self.options = options
    self.rows = options["rows"] as? [PlayerMap] ?? []
    self.update = update
    self.finish = finish
    super.init(frame: .zero)
    accessibilityViewIsModal = true
    let shade = UIControl()
    shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shade.backgroundColor = UIColor.black.withAlphaComponent(0.54)
    shade.addTarget(self, action: #selector(cancel), for: .touchUpInside)
    addSubview(shade)
    card.backgroundColor = options.color("background", .systemBackground)
    card.layer.cornerRadius = 28
    card.clipsToBounds = true
    addSubview(card)
    heading.text = options.string("title")
    heading.textColor = foreground
    heading.accessibilityTraits = .header
    heading.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("font18", 18)))
    card.addSubview(heading)
    body.contentInsetAdjustmentBehavior = .never
    card.addSubview(body)

    if kind == .gain, let row = rows.first {
      let control = PlayerSlider(accent, inactive: theme.color("container", .systemGray4), rgb: true)
      control.minimumValue = Float(row.value("min", 100))
      control.maximumValue = Float(row.value("max", 300))
      control.value = Float(row.value("value", 100))
      control.accessibilityLabel = heading.text
      control.addTarget(self, action: #selector(adjust), for: .valueChanged)
      control.addTarget(self, action: #selector(endAdjust), for: [.touchUpInside, .touchUpOutside, .touchCancel])
      body.addSubview(control)
      slider = control
      reading.backgroundColor = accent
      reading.textColor = theme.color("onPrimary", .white)
      reading.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("font14", 14)))
      reading.textAlignment = .center
      reading.layer.cornerRadius = 14
      reading.clipsToBounds = true
      reading.alpha = 0
      reading.isAccessibilityElement = false
      card.addSubview(reading)
      refreshReading()
      action("取消", index: -1, color: outline)
      action("确定", index: 0, color: accent)
    } else {
      for (index, row) in rows.enumerated() {
        if row.string("placement") == "footer" {
          action(row.string("label"), index: index, color: row.flag("keepOpen") ? accent : outline)
        } else {
          addRow(index, row)
        }
      }
    }
  }

  required init?(coder: NSCoder) { nil }

  private func action(_ title: String, index: Int, color: UIColor) {
    let button = UIButton(type: .system)
    button.tag = index
    button.setTitle(title, for: .normal)
    button.setTitleColor(color, for: .normal)
    button.titleLabel?.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("font14", 14)))
    button.titleLabel?.adjustsFontSizeToFitWidth = true
    button.addTarget(self, action: #selector(choose(_:)), for: .touchUpInside)
    card.addSubview(button)
    actions.append(button)
  }

  private func addRow(_ index: Int, _ row: PlayerMap) {
    let item = UIControl()
    item.tag = index
    item.isEnabled = row["enabled"] as? Bool != false
    item.accessibilityIdentifier = "player.option.\(index)"
    let selected = row.flag("selected")
    let name = UILabel()
    name.tag = 1
    name.textColor = foreground
    name.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("font14", 14)))
    name.numberOfLines = 0
    let value = row.string("note")
    name.text = row.string("label")
    if kind == .tracks {
      name.text = (selected ? "✓ " : "") + row.string("label") + (value.isEmpty ? "" : " (\(value))")
    } else if kind == .radio {
      let ring = UIView(frame: CGRect(x: 0, y: 0, width: 20, height: 20))
      ring.isUserInteractionEnabled = false
      ring.tag = 2
      ring.layer.borderColor = (selected ? accent : theme.color("variant", foreground)).cgColor
      ring.layer.borderWidth = 2
      ring.layer.cornerRadius = 10
      if selected {
        let dot = UIView(frame: CGRect(x: 5, y: 5, width: 10, height: 10))
        dot.backgroundColor = accent
        dot.layer.cornerRadius = 5
        ring.addSubview(dot)
      }
      item.addSubview(ring)
    }
    item.addSubview(name)
    if kind != .tracks && !value.isEmpty {
      if row.flag("selectable") {
        let text = UITextView()
        text.tag = 3
        text.isEditable = false
        text.isSelectable = true
        text.isScrollEnabled = false
        text.textContainer.lineFragmentPadding = 0
        text.textContainerInset = .zero
        text.backgroundColor = .clear
        text.font = .monospacedSystemFont(ofSize: CGFloat(theme.value("textSize", 13)), weight: .regular)
        text.textColor = theme.color("variant", foreground)
        text.tintColor = accent
        text.text = value
        item.addSubview(text)
      } else {
        let note = UILabel()
        note.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("textSize", 13)))
        note.textColor = theme.color("variant", foreground)
        note.numberOfLines = 0
        note.text = value
        notes[index] = note
        item.addSubview(note)
      }
    }
    item.isAccessibilityElement = !row.flag("selectable")
    item.accessibilityLabel = name.text
    item.accessibilityValue = notes[index]?.text
    item.accessibilityTraits = selected ? [.button, .selected] : .button
    item.addTarget(self, action: #selector(choose(_:)), for: .touchUpInside)
    body.addSubview(item)
    items.append(item)
  }

  func present(in window: UIWindow) {
    frame = window.bounds
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(self)
    setNeedsLayout()
    layoutIfNeeded()
    enter(.dialog)
    UIAccessibility.post(notification: .screenChanged, argument: heading)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let area = bounds.inset(by: safeAreaInsets)
    let cap: CGFloat = kind == .radio && !notes.isEmpty ? 320 : 420
    let w = max(1, min(cap, area.width - 80))
    let textWidth = max(1, w - 48)
    let titleHeight = max(24, ceil(heading.font.lineHeight))
    heading.frame = CGRect(x: 24, y: 24, width: textWidth, height: titleHeight)
    let y = heading.frame.maxY + (kind == .diagnostics ? 16 : kind == .gain ? 20 : 12)
    let spacing: CGFloat = 8
    let sum = actions.reduce(CGFloat(0)) { $0 + max(64, $1.intrinsicContentSize.width + 24) + spacing }
    let stack = sum - spacing > w - 32
    let footer: CGFloat = actions.isEmpty ? 12 : 20 + (stack ? 44 * CGFloat(actions.count) : 44)
    var content: CGFloat = 0
    if let slider {
      content = 48
      slider.frame = CGRect(x: 24, y: 0, width: textWidth, height: 40)
    }
    for item in items {
      guard let label = item.subviews.first(where: { $0.tag == 1 }) as? UILabel else { continue }
      let x: CGFloat = kind == .radio ? 64 : 24
      let width = max(1, w - x - 24)
      let maxSize = CGSize(width: width, height: .greatestFiniteMagnitude)
      let text: UIView? = notes[item.tag] ?? item.subviews.first(where: { $0.tag == 3 })
      let nameHeight = ceil(label.sizeThatFits(maxSize).height)
      let details = ceil(text?.sizeThatFits(maxSize).height ?? 0)
      let gap: CGFloat = details == 0 ? 0 : 3
      let height = max(details == 0 ? 48 : 64, nameHeight + gap + details + 16)
      let top = (height - nameHeight - gap - details) / 2
      item.frame = CGRect(x: 0, y: content, width: w, height: height)
      label.frame = CGRect(x: x, y: top, width: width, height: nameHeight)
      text?.frame = CGRect(x: x, y: label.frame.maxY + gap, width: width, height: details)
      item.subviews.first(where: { $0.tag == 2 })?.center = CGPoint(x: 34, y: height / 2)
      content += height
    }
    let h = min(max(1, area.height - 48), y + content + footer)
    card.frame = CGRect(x: area.midX - w / 2, y: area.midY - h / 2, width: w, height: h)
    body.frame = CGRect(x: 0, y: y, width: w, height: max(1, h - y - footer))
    body.contentSize = CGSize(width: w, height: content)
    var right = w - 16
    for (i, button) in actions.reversed().enumerated() {
      let width = max(1, min(w - 32, max(64, ceil(button.intrinsicContentSize.width) + 24)))
      button.frame = CGRect(x: right - width, y: h - 64 - (stack ? 44 * CGFloat(i) : 0), width: width, height: 44)
      if !stack { right -= width + spacing }
    }
    refreshReading()
  }

  func changeNote(_ data: PlayerMap) {
    guard !dismissing, let request = options["request"] as? Int, request == data["request"] as? Int,
          let i = data["index"] as? Int, let note = notes[i] else { return }
    note.text = data.string("note")
    note.superview?.accessibilityValue = note.text
    setNeedsLayout()
  }

  private func refreshReading() {
    guard let control = slider, let row = rows.first else { return }
    let span = max(1, control.maximumValue - control.minimumValue)
    let ratio = CGFloat((control.value - control.minimumValue) / span)
    let x = control.frame.minX + control.frame.width * ratio
    reading.frame = CGRect(x: min(max(4, x - 30), max(4, card.bounds.width - 64)),
                           y: body.frame.minY - 24, width: 60, height: 28)
    reading.text = String(Int(control.value.rounded())) + row.string("unit")
    control.accessibilityValue = reading.text
  }

  @objc private func adjust() {
    guard let control = slider, let row = rows.first else { return }
    let step = max(1, Float(row.value("step", 5)))
    control.value = control.minimumValue + ((control.value - control.minimumValue) / step).rounded() * step
    refreshReading()
    reading.alpha = 1
  }

  @objc private func endAdjust() {
    UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.1,
                   delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) { self.reading.alpha = 0 }
  }

  @objc private func choose(_ sender: UIControl) {
    guard !dismissing, sender.isEnabled else { return }
    let index = sender.tag
    guard rows.indices.contains(index) else { cancel(); return }
    if let slider {
      complete(["index": index, "phase": "confirm", "value": Double(slider.value)])
    } else if rows[index].flag("keepOpen") {
      update(["index": index, "phase": "invoke"])
    } else {
      complete(["index": index, "phase": "tap"])
    }
  }

  #if targetEnvironment(simulator)
  func layoutSample() -> PlayerMap {
    layoutIfNeeded()
    let safe = bounds.inset(by: safeAreaInsets)
    var result: PlayerMap = [
      "centered": abs(card.center.x - safe.midX) < 0.01 && abs(card.center.y - safe.midY) < 0.01,
      "items": items.count, "actions": actions.count, "width": Double(card.bounds.width),
      "note": notes[0]?.text ?? "", "clipped": body.frame.maxY > card.bounds.height
    ]
    if let slider {
      slider.value = 147
      adjust()
      result["preview"] = reading.text ?? ""
    }
    return result
  }
  #endif

  override func cancel() { complete(["index": -1]) }
  private func complete(_ value: PlayerMap) {
    guard let finish else { return }
    leave { [weak self] in
      self?.finish = nil
      self?.removeFromSuperview()
      finish(value)
    }
  }
}
#endif
