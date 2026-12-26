#if os(iOS)
import UIKit
import Flutter

/// No credentials, reply identities, or authorization decisions are stored by
/// the text view. A result belongs to exactly one presentation of this form.
final class PlayerComposer: PlayerModal, UITextFieldDelegate {
  private let card = UIView()
  private let shade = UIControl()
  private var keyboardHeight: CGFloat = 0
  private let input = UITextField()
  private let send = UIButton(type: .custom)
  private let toggle = UIButton(type: .custom)
  private let clear = UIButton(type: .custom)
  private let reply = UIButton(type: .system)
  private let medal = UIButton(type: .system)
  private let options: PlayerMap
  private let update: (String, PlayerMap) -> Void
  private var finish: FlutterResult?
  private let live: Bool
  private let serial: Int
  private var keyboard: NSObjectProtocol?
  private var obstruction: CGRect = .null
  private var editingOptions = false
  private var style: ComposerStyle?
  private var emotes: ComposerEmotes?
  private weak var picker: PlayerColorPicker?
  private var outline: UIColor { options.color("outline", foreground.withAlphaComponent(0.55)) }
  private var variant: UIColor { options.color("variant", foreground) }
  private var accent: UIColor { options.color("accent", .systemBlue) }
  private var foreground: UIColor { options.color("foreground", .label) }

  init(options: PlayerMap, update: @escaping (String, PlayerMap) -> Void, finish: @escaping FlutterResult) {
    self.options = options
    self.update = update
    self.finish = finish
    serial = options["serial"] as? Int ?? -1
    live = options.flag("live")
    super.init(frame: .zero)
    accessibilityViewIsModal = true
    shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shade.backgroundColor = live ? .clear : UIColor(piliARGB: 0x80000000)
    shade.addTarget(self, action: #selector(cancel), for: .touchUpInside)
    addSubview(shade)
    card.backgroundColor = options.color("background", .systemBackground)
    card.layer.cornerRadius = 12
    card.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    card.clipsToBounds = true
    addSubview(card)
    input.backgroundColor = .clear
    input.delegate = self
    input.text = options.string("text")
    input.textColor = foreground
    input.font = .systemFont(ofSize: 16)
    input.tintColor = accent
    input.accessibilityLabel = "输入弹幕内容"
    input.attributedPlaceholder = NSAttributedString(string: "输入弹幕内容",
                            attributes: [.foregroundColor: outline, .font: UIFont.systemFont(ofSize: live ? 14 : 15)])
    input.returnKeyType = .send
    input.enablesReturnKeyAutomatically = true
    input.addTarget(self, action: #selector(textChanged), for: .editingChanged)
    input.addTarget(self, action: #selector(keyboardMode), for: .editingDidBegin)
    card.addSubview(input)
    for (key, button, title, selector) in [
      ("toggle", toggle, live ? "表情" : "弹幕样式", #selector(togglePanel)),
      ("send", send, "发送", #selector(publish)),
      ("clear", clear, "清空", #selector(erase))] {
      if let glyph = options[key] as? PlayerMap {
        let label = UILabel()
        if PlayerIcons.apply(glyph, to: label) {
          button.titleLabel?.font = label.font
          button.setTitle(label.text, for: .normal)
        }
      }
      if button.currentTitle == nil { button.setTitle(title, for: .normal) }
      button.accessibilityLabel = title
      button.setTitleColor(variant, for: .normal)
      button.addTarget(self, action: selector, for: .touchUpInside)
      card.addSubview(button)
    }
    for (button, key, target) in [(reply, "reply", #selector(clearReply)), (medal, "medal", #selector(showMedal))] {
      button.isHidden = options.string(key).isEmpty
      button.setTitle(options.string(key), for: .normal)
      button.setTitleColor(accent, for: .normal)
      button.titleLabel?.font = .systemFont(ofSize: 13)
      button.addTarget(self, action: target, for: .touchUpInside)
      card.addSubview(button)
    }
    reply.accessibilityHint = "取消回复"
    if live {
      let emotes = ComposerEmotes(foreground: foreground, accent: accent)
      emotes.request = { [weak self] in
        guard let self else { return }
        self.update("loadEmotes", ["serial":self.serial])
      }
      emotes.select = { [weak self] item in
        guard let self else { return }
        if let id = item["direct"] as? Int { self.complete("send", direct: id) }
        else {
          self.input.insertText(item.string("title"))
          self.textChanged()
        }
      }
      card.addSubview(emotes)
      self.emotes = emotes
    } else {
      let style = ComposerStyle(options, foreground: foreground, accent: accent)
      style.pick = { [weak self] in self?.pickColor() }
      card.addSubview(style)
      self.style = style
    }
    editingOptions = live && options.flag("emoji")
    textChanged()
  }
  required init?(coder: NSCoder) { nil }
  deinit { if let keyboard { NotificationCenter.default.removeObserver(keyboard) } }

  func present(in window: UIWindow) {
    frame = window.bounds
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(self)
    keyboard = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification,
      object: nil, queue: .main) { [weak self] note in
        guard let self, let rect = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        self.obstruction = self.convert(rect, from: nil)
        if self.obstruction.intersects(self.bounds), self.obstruction.width > self.bounds.width * 0.6 {
          self.keyboardHeight = max(0, self.bounds.maxY - self.obstruction.minY)
        }
        self.setNeedsLayout()
        let time = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        UIView.animate(withDuration: time, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
          self.layoutIfNeeded()
        }
      }
    setNeedsLayout()
    layoutIfNeeded()
    enter(.publish, sheet: card, scrim: shade)
    if editingOptions { emotes?.load() }
    else if options["autofocus"] as? Bool != false { input.becomeFirstResponder() }
    UIAccessibility.post(notification: .screenChanged, argument: input)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let insets = safeAreaInsets
    var available = bounds.inset(by: insets)
    if !editingOptions && available.intersects(obstruction) && obstruction.width > available.width * 0.6 {
      available.size.height = max(52, obstruction.minY - available.minY)
    }
    let width = min(live ? 640 : 450, available.width)
    let minimum = CGFloat(options.value("panelHeight", traitCollection.userInterfaceIdiom == .pad ? 300 : 170))
    let panelHeight = editingOptions ? max(minimum, keyboardHeight) : 0
    let bottom = available.maxY >= bounds.maxY - insets.bottom ? insets.bottom : 0
    let height = min(available.height + bottom, 50 + (editingOptions ? panelHeight : bottom))
    card.frame = CGRect(x: available.midX - width / 2, y: available.maxY + bottom - height,
                        width: width, height: height)
    toggle.frame = CGRect(x: 8, y: 8, width: 36, height: 36)
    toggle.setTitleColor(editingOptions ? accent : variant, for: .normal)
    var start = toggle.frame.maxX + 12
    for button in [medal,reply] where !button.isHidden {
      let w = min(max(0, width / 5), ceil(button.intrinsicContentSize.width) + 8)
      button.frame = CGRect(x: start, y: 4, width: w, height: 44)
      start += w + 4
    }
    send.frame = CGRect(x: width - 44, y: 8, width: 36, height: 36)
    clear.frame = CGRect(x: send.frame.minX - 48, y: 8, width: 36, height: 36)
    let end = clear.isHidden ? send.frame.minX - 12 : clear.frame.minX
    input.frame = CGRect(x: start, y: 2, width: max(12, end - start), height: 48)
    let panel = CGRect(x: 0, y: 50, width: width, height: max(0, height - 50))
    style?.frame = panel
    style?.isHidden = !editingOptions
    emotes?.frame = panel
    emotes?.isHidden = !editingOptions
  }

  func receive(_ data: PlayerMap) {
    if serial == data["serial"] as? Int { emotes?.show(data["groups"] as? [PlayerMap] ?? []) }
  }

  @objc private func textChanged() {
    // Enforce the original 100 grapheme limit only after IME composition.
    if !live, input.markedTextRange == nil, let text = input.text, text.count > 100 {
      input.text = String(text.prefix(100))
    }
    let text = input.text ?? ""
    send.isEnabled = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && input.markedTextRange == nil
    send.setTitleColor(send.isEnabled ? accent : outline, for: .normal)
    send.setTitleColor(outline, for: .disabled)
    clear.isHidden = text.isEmpty && reply.isHidden
    setNeedsLayout()
  }

  @objc private func erase() { input.text = ""; clearReply() }
  @objc private func clearReply() { reply.isHidden = true; textChanged() }
  @objc private func keyboardMode() { editingOptions = false; setNeedsLayout() }
  @objc private func togglePanel() {
    editingOptions.toggle()
    if editingOptions { input.resignFirstResponder(); emotes?.load() }
    else { input.becomeFirstResponder() }
    setNeedsLayout()
    if window != nil {
      UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25, delay: 0,
                     options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut]) {
        self.layoutIfNeeded()
      }
    }
  }
  func textFieldShouldReturn(_ textField: UITextField) -> Bool { publish(); return false }

  #if targetEnvironment(simulator)
  func layoutSample() -> PlayerMap {
    layoutIfNeeded()
    var state: PlayerMap = ["width": Double(card.bounds.width),
      "safe": Double(bounds.inset(by: safeAreaInsets).width),
      "button": Double(send.bounds.width), "live": live]
    if !live {
      togglePanel()
      layoutIfNeeded()
      pickColor()
      state["picker"] = picker?.previewSample()
    }
    return state
  }
  #endif

  private func pickColor() {
    guard picker == nil, let style, !dismissing else { return }
    let chooser = PlayerColorPicker(options: options, color: style.color) { [weak self] value in
      guard let self, self.finish != nil, !self.dismissing else { return }
      if let value { self.style?.use(value) }
      self.picker = nil
    }
    picker = chooser
    chooser.present(in: self)
  }

  @objc private func publish() {
    textChanged()
    if send.isEnabled { complete("send") }
  }

  @objc private func showMedal() { complete("medal") }
  override func cancel() { complete("cancel") }

  private func complete(_ action: String, direct: Int? = nil) {
    guard let finish else { return }
    picker?.tearDown()
    endEditing(true)
    var result: PlayerMap = ["action":action,"text":input.text ?? "","reply":!reply.isHidden]
    if let style {
      result["mode"] = style.mode
      result["size"] = style.fontSize
      result["color"] = Int(style.color)
    }
    if let direct { result["direct"] = direct }
    leave { [weak self] in
      self?.finish = nil
      self?.removeFromSuperview()
      finish(result)
    }
  }
}

private final class ComposerStyle: UIScrollView {
  private let options: PlayerMap
  private var choices = [[UIButton]]()
  private var headings = [UILabel]()
  private var chips = [UIButton]()
  private var palette: [UInt32]
  private let presetCount: Int
  private let accent: UIColor
  private let foreground: UIColor
  private let divider = UIView()
  private(set) var color: UInt32
  private(set) var mode: Int
  private(set) var fontSize: Int
  var pick: (() -> Void)?

  init(_ options: PlayerMap, foreground: UIColor, accent: UIColor) {
    self.options = options
    self.accent = accent
    self.foreground = foreground
    palette = (options["colors"] as? [NSNumber] ?? []).map { $0.uint32Value }
    presetCount = palette.count
    color = (options["color"] as? NSNumber)?.uint32Value ?? 0xffffffff
    mode = [1, 5, 4].contains(options["mode"] as? Int ?? 0) ? (options["mode"] as? Int ?? 1) : 1
    fontSize = options["size"] as? Int == 18 ? 18 : 25
    super.init(frame: .zero)
    contentInsetAdjustmentBehavior = .never
    divider.backgroundColor = options.color("outline", foreground).withAlphaComponent(0.1)
    addSubview(divider)
    for text in ["弹幕字号", "弹幕样式", "弹幕颜色"] {
      let label = UILabel()
      label.font = .systemFont(ofSize: 15)
      label.textColor = foreground
      label.text = text
      headings.append(label)
      addSubview(label)
    }
    for row in [[(18, "小"), (25, "标准")], [(1, "滚动"), (5, "顶部"), (4, "底部")]] {
      var buttons = [UIButton]()
      for (code, title) in row {
        let button = UIButton(type: .custom)
        button.tag = code
        button.layer.cornerRadius = 8
        button.titleLabel?.font = .systemFont(ofSize: 14)
        button.setTitle(title, for: .normal)
        button.addTarget(self, action: #selector(selectStyle(_:)), for: .touchUpInside)
        addSubview(button)
        buttons.append(button)
      }
      choices.append(buttons)
    }
    updateChoices()
    use(color)
  }
  required init?(coder: NSCoder) { nil }

  @objc private func selectStyle(_ button: UIButton) {
    if button.tag == 18 || button.tag == 25 { fontSize = button.tag } else { mode = button.tag }
    updateChoices()
  }

  private func updateChoices() {
    for row in choices {
      for button in row {
        let active = button.tag == fontSize || button.tag == mode
        button.backgroundColor = active ? options.color("container", accent) :
          options.color("inactive", foreground.withAlphaComponent(0.05))
        button.setTitleColor(active ? options.color("onContainer") : options.color("outline", foreground),
                             for: .normal)
        button.accessibilityTraits = active ? [.button, .selected] : .button
      }
    }
  }

  func use(_ value: UInt32) {
    color = value
    if palette.count > presetCount { palette.removeLast() }
    if !palette.contains(value) { palette.append(value) }
    chips.forEach { $0.removeFromSuperview() }
    chips.removeAll()
    for index in 0...palette.count {
      let chip = UIButton(type: .custom)
      chip.tag = index
      chip.layer.cornerRadius = 8
      chip.isAccessibilityElement = true
      if index == palette.count {
        let label = UILabel()
        if let glyph = options["edit"] as? PlayerMap, PlayerIcons.apply(glyph, to: label) {
          chip.titleLabel?.font = label.font
          chip.setTitle(label.text, for: .normal)
        } else { chip.setTitle("编辑", for: .normal) }
        chip.setTitleColor(options.color("onContainer", foreground), for: .normal)
        chip.backgroundColor = options.color("container", accent)
        chip.accessibilityLabel = "自定义颜色"
      } else {
        let argb = palette[index]
        let fill = UIView()
        fill.isUserInteractionEnabled = false
        fill.layer.cornerRadius = 6
        fill.clipsToBounds = true
        chip.addSubview(fill)
        if argb == 0 {
          let gradient = CAGradientLayer()
          gradient.colors = [UIColor(piliARGB: 0xffdd94da).cgColor, UIColor(piliARGB: 0xff72b2ea).cgColor]
          gradient.startPoint = CGPoint(x: 0, y: 0.5)
          gradient.endPoint = CGPoint(x: 1, y: 0.5)
          fill.layer.addSublayer(gradient)
          let inner = UIView()
          inner.layer.cornerRadius = 4
          inner.backgroundColor = .white
          fill.addSubview(inner)
          chip.accessibilityLabel = "渐变色"
        } else {
          fill.backgroundColor = UIColor(piliARGB: argb)
          chip.accessibilityLabel = String(format: "#%06X", argb & 0xffffff)
        }
        if argb == color {
          chip.layer.borderWidth = 2
          chip.layer.borderColor = accent.cgColor
          chip.accessibilityTraits.insert(.selected)
        }
      }
      chip.addTarget(self, action: #selector(selectChip(_:)), for: .touchUpInside)
      chips.append(chip)
      addSubview(chip)
    }
    setNeedsLayout()
  }

  @objc private func selectChip(_ sender: UIButton) {
    if palette.indices.contains(sender.tag) { use(palette[sender.tag]) } else { pick?() }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    divider.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1)
    let labelWidth = min(ceil(headings[0].intrinsicContentSize.width), max(0, bounds.width / 3))
    let x = 16 + labelWidth + 16
    let width = max(1, bounds.width - x - 16)
    for (index, label) in headings.enumerated() {
      let y = 13 + CGFloat(index) * 42
      label.frame = CGRect(x: 16, y: y, width: labelWidth, height: index == 2 ? 21 : 30)
      if index < choices.count {
        let buttons = choices[index]
        let w = max(1, (width + 5) / CGFloat(buttons.count) - 5)
        for (column, button) in buttons.enumerated() {
          button.frame = CGRect(x: x + CGFloat(column) * (w + 5), y: y, width: w, height: 30)
        }
      }
    }
    let columns = max(1, Int(ceil(width / 46)))
    let stride = (width + 4) / CGFloat(columns)
    let side = max(1, stride - 4)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (i, chip) in chips.enumerated() {
      let rect = CGRect(x: x + CGFloat(i % columns) * stride, y: 97 + CGFloat(i / columns) * stride,
                        width: side, height: side)
      chip.frame = i == palette.count ? rect.insetBy(dx: 2, dy: 2) : rect
      guard i < palette.count, let fill = chip.subviews.first else { continue }
      let inset: CGFloat = palette[i] == color ? 4 : 2
      fill.frame = chip.bounds.insetBy(dx: inset, dy: inset)
      if palette[i] == 0 {
        fill.layer.sublayers?.first?.frame = fill.bounds
        fill.subviews.first?.frame = fill.bounds.insetBy(dx: 5, dy: 5)
      }
    }
    CATransaction.commit()
    let rows = (chips.count + columns - 1) / columns
    contentSize = CGSize(width: bounds.width, height: 105 + CGFloat(rows) * stride + safeAreaInsets.bottom)
  }
}
#endif
