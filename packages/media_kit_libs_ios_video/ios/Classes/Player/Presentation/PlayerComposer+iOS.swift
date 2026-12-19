#if os(iOS)
import UIKit
import Flutter

/// No credentials, reply identities, or authorization decisions are stored by
/// the text view. A result belongs to exactly one presentation of this form.
final class PlayerComposer: UIView, UITextFieldDelegate, UIColorPickerViewControllerDelegate {
  private let card = UIView()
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
  private weak var picker: UIColorPickerViewController?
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
    let shade = UIControl()
    shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shade.backgroundColor = live ? .clear : UIColor.black.withAlphaComponent(0.3)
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
                            attributes: [.foregroundColor: foreground.withAlphaComponent(0.55)])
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
      button.setTitleColor(foreground, for: .normal)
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
        self.setNeedsLayout()
        let time = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        UIView.animate(withDuration: time, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
          self.layoutIfNeeded()
        }
      }
    setNeedsLayout()
    layoutIfNeeded()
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
    let width = min(640, available.width)
    let height = min(available.height, 52 + (editingOptions ? 240 : 0))
    let bottom = available.maxY >= bounds.maxY - insets.bottom ? insets.bottom : 0
    card.frame = CGRect(x: available.midX - width / 2, y: available.maxY - height,
                        width: width, height: height + bottom)
    toggle.frame = CGRect(x: 4, y: 4, width: 42, height: 44)
    toggle.setTitleColor(editingOptions ? accent : foreground, for: .normal)
    var start = toggle.frame.maxX + 4
    for button in [medal,reply] where !button.isHidden {
      let w = min(max(0, width / 5), ceil(button.intrinsicContentSize.width) + 8)
      button.frame = CGRect(x: start, y: 4, width: w, height: 44)
      start += w + 4
    }
    send.frame = CGRect(x: width - 48, y: 4, width: 44, height: 44)
    clear.frame = CGRect(x: width - 88, y: 4, width: 38, height: 44)
    let end = clear.isHidden ? send.frame.minX : clear.frame.minX
    input.frame = CGRect(x: start, y: 4, width: max(12, end - 6 - start), height: 44)
    let panel = CGRect(x: 0, y: 52, width: width, height: max(0,height - 52))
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
    send.setTitleColor(send.isEnabled ? accent : foreground.withAlphaComponent(0.42), for: .normal)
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
  }
  func textFieldShouldReturn(_ textField: UITextField) -> Bool { publish(); return false }

  private func pickColor() {
    guard picker == nil, let style, var presenter = window?.rootViewController else { return }
    while let next = presenter.presentedViewController { presenter = next }
    let chooser = UIColorPickerViewController()
    chooser.supportsAlpha = false
    chooser.selectedColor = UIColor(piliARGB: style.color == 0 ? 0xffffffff : style.color)
    chooser.delegate = self
    picker = chooser
    presenter.present(chooser, animated: true)
  }

  func colorPickerViewControllerDidSelectColor(_ viewController: UIColorPickerViewController) {
    guard picker === viewController, finish != nil else { return }
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
    guard viewController.selectedColor.getRed(&r, green:&g, blue:&b, alpha:&a) else { return }
    func byte(_ channel: CGFloat) -> UInt32 { UInt32((min(1,max(0,channel)) * 255).rounded()) }
    style?.use(0xff000000 | (byte(r) << 16) | (byte(g) << 8) | byte(b))
  }

  @objc private func publish() {
    textChanged()
    if send.isEnabled { complete("send") }
  }

  @objc private func showMedal() { complete("medal") }
  @objc func cancel() { complete("cancel") }
  override func accessibilityPerformEscape() -> Bool { cancel(); return true }

  private func complete(_ action: String, direct: Int? = nil) {
    guard let finish else { return }
    self.finish = nil
    picker?.dismiss(animated: false)
    endEditing(true)
    var result: PlayerMap = ["action":action,"text":input.text ?? "","reply":!reply.isHidden]
    if let style {
      result["mode"] = style.mode
      result["size"] = style.fontSize
      result["color"] = Int(style.color)
    }
    if let direct { result["direct"] = direct }
    removeFromSuperview()
    finish(result)
  }
}

private final class ComposerStyle: UIScrollView {
  private let sizes = UISegmentedControl(items: ["小", "标准"])
  private let modes = UISegmentedControl(items: ["滚动", "顶部", "底部"])
  private var headings = [UILabel]()
  private var chips = [UIButton]()
  private var palette: [UInt32]
  private let presetCount: Int
  private(set) var color: UInt32
  private let accent: UIColor
  private let foreground: UIColor
  var pick: (() -> Void)?
  var mode: Int { [1,5,4][max(0,modes.selectedSegmentIndex)] }
  var fontSize: Int { sizes.selectedSegmentIndex == 0 ? 18 : 25 }

  init(_ options: PlayerMap, foreground: UIColor, accent: UIColor) {
    self.accent = accent
    self.foreground = foreground
    palette = (options["colors"] as? [NSNumber] ?? []).map { $0.uint32Value }
    presetCount = palette.count
    color = (options["color"] as? NSNumber)?.uint32Value ?? 0xffffffff
    super.init(frame: .zero)
    for text in ["弹幕字号","弹幕样式","弹幕颜色"] {
      let label = UILabel()
      label.font = .systemFont(ofSize: 15)
      label.textColor = foreground
      label.text = text
      headings.append(label)
      addSubview(label)
    }
    sizes.selectedSegmentIndex = options["size"] as? Int == 18 ? 0 : 1
    modes.selectedSegmentIndex = [1,5,4].firstIndex(of: options["mode"] as? Int ?? 1) ?? 0
    for control in [sizes,modes] {
      control.selectedSegmentTintColor = accent
      control.setTitleTextAttributes([.foregroundColor:foreground], for: .normal)
      control.setTitleTextAttributes([.foregroundColor:UIColor.white], for: .selected)
      addSubview(control)
    }
    use(color)
  }
  required init?(coder: NSCoder) { nil }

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
      chip.layer.borderWidth = 1
      chip.layer.borderColor = foreground.withAlphaComponent(0.25).cgColor
      if index == palette.count {
        chip.setImage(UIImage(systemName: "eyedropper"), for: .normal)
        chip.accessibilityLabel = "自定义颜色"
      } else {
        let argb = palette[index]
        if argb == 0 {
          chip.setTitle("彩", for: .normal)
          chip.backgroundColor = accent
          chip.accessibilityLabel = "渐变色"
        } else {
          chip.backgroundColor = UIColor(piliARGB: argb)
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
    for (index, label) in headings.enumerated() {
      label.frame = CGRect(x: 16, y: CGFloat(index * 46 + 8), width: 72, height: 34)
    }
    let width = max(0, bounds.width - 106)
    sizes.frame = CGRect(x: 90, y: 8, width: min(154, width), height: 34)
    modes.frame = CGRect(x: 90, y: 54, width: min(252,width), height: 34)
    let count = max(1, Int(width / 38))
    for (i, chip) in chips.enumerated() {
      chip.frame = CGRect(x: 90 + CGFloat(i % count) * 38, y: 100 + CGFloat(i / count) * 38,
                          width: 32, height: 32)
    }
    contentSize = CGSize(width: bounds.width, height: 115 + CGFloat((chips.count + count - 1) / count) * 38)
  }
}
#endif
