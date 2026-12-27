#if os(iOS)
import UIKit

/// Retain UIControl tracking, VoiceOver and keyboard adjustments, using the
/// same track and thumb sizes as MSliderTrackShape and SlideColorPicker.
final class PlayerSlider: UISlider {
  private let thickness: CGFloat

  init(_ accent: UIColor, inactive: UIColor, rgb: Bool = false) {
    thickness = rgb ? 10 : 3
    super.init(frame: .zero)
    let thumb = rgb ? CGSize(width: 4, height: 25) : CGSize(width: 12, height: 12)
    let style = UIGraphicsImageRenderer(size: thumb).image { _ in
      accent.setFill()
      UIBezierPath(roundedRect: CGRect(origin: .zero, size: thumb), cornerRadius: thumb.width / 2).fill()
    }
    setThumbImage(style, for: .normal)
    setThumbImage(style, for: .highlighted)
    minimumTrackTintColor = accent
    maximumTrackTintColor = inactive
    tintColor = accent
  }
  required init?(coder: NSCoder) { nil }
  override func trackRect(forBounds bounds: CGRect) -> CGRect {
    CGRect(x: 0, y: bounds.midY - thickness / 2, width: bounds.width, height: thickness)
  }
}

/// Native version of the send-danmaku RGB editor. A partially typed hex
/// value never overwrites the previous colour. Only OK commits the preview.
final class PlayerColorPicker: PlayerModal, UITextFieldDelegate {
  private let card = UIScrollView()
  private let title = UILabel()
  private let preview = UIView()
  private let hex = UITextField()
  private let underline = UIView()
  private let cancelButton = UIButton(type: .system)
  private let acceptButton = UIButton(type: .system)
  private var sliders = [PlayerSlider]()
  private var channels = [UILabel]()
  private var readings = [UILabel]()
  private var rgb: UInt32
  private let result: (UInt32?) -> Void
  private var keyboard: NSObjectProtocol?
  private var obstruction = CGRect.null

  init(options: PlayerMap, color: UInt32, result: @escaping (UInt32?) -> Void) {
    self.rgb = color & 0xffffff
    self.result = result
    super.init(frame: .zero)
    accessibilityViewIsModal = true
    let accent = options.color("accent", .systemBlue)
    let foreground = options.color("foreground", .label)
    let outline = options.color("outline", .secondaryLabel)
    let inactive = options.color("inactive", .systemGray4)
    let shade = UIControl()
    shade.backgroundColor = UIColor(piliARGB: 0x8a000000)
    shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shade.addTarget(self, action: #selector(cancel), for: .touchUpInside)
    addSubview(shade)
    card.backgroundColor = options.color("dialog", .secondarySystemBackground)
    card.contentInsetAdjustmentBehavior = .never
    card.layer.cornerRadius = 28
    card.clipsToBounds = true
    addSubview(card)
    title.text = "Color Picker"
    title.font = PlayerIcons.textFont(options, size: CGFloat(options.value("font18", 18)))
    title.textColor = foreground
    title.accessibilityTraits = .header
    let prefix = UILabel()
    prefix.text = "#"
    prefix.textColor = foreground
    prefix.sizeToFit()
    hex.leftView = prefix
    hex.leftViewMode = .always
    hex.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
    hex.textColor = foreground
    hex.tintColor = accent
    hex.keyboardType = .asciiCapable
    hex.autocorrectionType = .no
    hex.autocapitalizationType = .allCharacters
    hex.returnKeyType = .done
    hex.delegate = self
    hex.accessibilityLabel = "十六进制颜色"
    hex.addTarget(self, action: #selector(edited), for: .editingChanged)
    underline.backgroundColor = outline
    for view in [title, preview, hex, underline] { card.addSubview(view) }
    for (index, name) in ["R", "G", "B"].enumerated() {
      let channel = UILabel(), reading = UILabel()
      channel.text = name
      for label in [channel, reading] {
        label.font = .systemFont(ofSize: 14)
        label.textColor = foreground
        card.addSubview(label)
      }
      let slider = PlayerSlider(accent, inactive: inactive, rgb: true)
      slider.tag = index
      slider.maximumValue = 255
      slider.accessibilityLabel = name
      slider.addTarget(self, action: #selector(slid(_:)), for: .valueChanged)
      card.addSubview(slider)
      channels.append(channel)
      sliders.append(slider)
      readings.append(reading)
    }
    for (button, text, tint, target) in [(cancelButton, "取消", outline, #selector(cancel)),
                                        (acceptButton, "确定", accent, #selector(accept))] {
      button.setTitle(text, for: .normal)
      button.setTitleColor(tint, for: .normal)
      button.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
      button.addTarget(self, action: target, for: .touchUpInside)
      card.addSubview(button)
    }
    refresh()
  }
  required init?(coder: NSCoder) { nil }
  deinit { if let keyboard { NotificationCenter.default.removeObserver(keyboard) } }

  func present(in parent: UIView) {
    frame = parent.bounds
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    parent.addSubview(self)
    keyboard = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification,
      object: nil, queue: .main) { [weak self] note in
      guard let self, let rect = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
      self.obstruction = self.convert(rect, from: nil)
      self.setNeedsLayout()
      self.layoutIfNeeded()
      if self.hex.isFirstResponder { self.card.scrollRectToVisible(self.hex.frame, animated: true) }
    }
    enter(.dialog)
    UIAccessibility.post(notification: .screenChanged, argument: title)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    var safe = bounds.inset(by: safeAreaInsets)
    if safe.intersects(obstruction), obstruction.width > safe.width * 0.6 {
      safe.size.height = max(1, obstruction.minY - safe.minY)
    }
    let w = max(1, min(420, safe.width - 80)), h = max(1, min(406, safe.height - 48))
    card.frame = CGRect(x: safe.midX - w / 2, y: safe.midY - h / 2, width: w, height: h)
    card.contentSize = CGSize(width: w, height: 406)
    title.frame = CGRect(x: 24, y: 24, width: max(1, w - 48), height: 24)
    preview.frame = CGRect(x: 0, y: 64, width: w, height: 100)
    hex.frame = CGRect(x: (w - 72) / 2, y: 174, width: 72, height: 30)
    underline.frame = CGRect(x: hex.frame.minX, y: 204, width: 72, height: 1)
    for index in sliders.indices {
      let y = 205 + CGFloat(index) * 45
      channels[index].frame = CGRect(x: 16, y: y, width: 16, height: 45)
      sliders[index].frame = CGRect(x: 44, y: y, width: max(1, w - 97), height: 45)
      readings[index].frame = CGRect(x: w - 41, y: y, width: 41, height: 45)
    }
    cancelButton.frame = CGRect(x: w - 144, y: 342, width: 64, height: 48)
    acceptButton.frame = CGRect(x: w - 80, y: 342, width: 64, height: 48)
  }

  #if targetEnvironment(simulator)
  func previewSample() -> PlayerMap {
    let original = rgb
    hex.text = "abc"
    edited()
    let kept = rgb == original
    hex.text = "#3a!f52c"
    edited()
    let components = sliders.map { Int($0.value) }
    sliders[1].value = 37
    slid(sliders[1])
    return ["partial": kept, "components": components, "hex": hex.text ?? ""]
  }
  #endif

  @objc private func edited() {
    guard hex.markedTextRange == nil else { return }
    let filtered = (hex.text ?? "").uppercased().filter { "0123456789ABCDEF".contains($0) }
    let value = String(filtered.prefix(6))
    if hex.text != value { hex.text = value }
    if value.count == 6, let color = UInt32(value, radix: 16) {
      rgb = color
      refresh(updateField: false)
    }
  }

  private func refresh(updateField: Bool = true) {
    preview.backgroundColor = UIColor(piliARGB: 0xff000000 | rgb)
    if updateField { hex.text = String(format: "%06X", rgb) }
    for index in sliders.indices {
      let byte = (rgb >> ((2 - index) * 8)) & 255
      sliders[index].value = Float(byte)
      readings[index].text = String(byte)
      sliders[index].accessibilityValue = String(byte)
    }
  }

  @objc private func slid(_ slider: PlayerSlider) {
    let shift = (2 - slider.tag) * 8
    rgb = (rgb & ~(UInt32(255) << shift)) | (UInt32(slider.value.rounded()) << shift)
    refresh()
  }

  func textFieldShouldReturn(_ textField: UITextField) -> Bool { textField.resignFirstResponder(); return false }
  @objc private func accept() { resolve(0xff000000 | rgb) }
  override func cancel() { resolve(nil) }
  private func resolve(_ color: UInt32?) {
    endEditing(true)
    leave { [weak self] in
      guard let self else { return }
      self.removeFromSuperview()
      self.result(color)
    }
  }
}
#endif
