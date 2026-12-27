#if os(iOS)
import UIKit
import Flutter

/// Transient input owned by a single inline/fullscreen player. The original
/// controller keeps drafts and makes the final decision to execute an action.
final class PlayerForm: PlayerModal, UIPickerViewDelegate, UIPickerViewDataSource {
  private let card = UIScrollView()
  private let content = UIStackView()
  private let hours = UIPickerView()
  private let minutes = UIPickerView()
  private var sources = [PlayerURLField]()
  private let options: PlayerMap
  private var fields: [UITextField] = []
  private var finish: FlutterResult?
  private var keyboard: NSObjectProtocol?
  private var obstruction = CGRect.null
  private var time: Bool { options.flag("time") }

  init(options: PlayerMap, finish: @escaping FlutterResult) {
    self.options = options
    self.finish = finish
    super.init(frame: .zero)
    accessibilityViewIsModal = true
    backgroundColor = UIColor(piliARGB: 0x8A000000)
    let shield = UIControl()
    shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shield.addTarget(self, action: #selector(cancel), for: .touchUpInside)
    addSubview(shield)
    card.contentInsetAdjustmentBehavior = .never
    card.layer.cornerRadius = 28
    card.clipsToBounds = true
    card.backgroundColor = options.color("background", .systemBackground)
    addSubview(card)
    content.axis = .vertical
    let rows = options["fields"] as? [PlayerMap] ?? []
    let urls = !rows.isEmpty && rows.allSatisfy { $0.flag("url") }
    content.spacing = time ? 0 : urls ? 20 : 14
    card.addSubview(content)
    let color = options.color("foreground", .label)
    let heading = UILabel()
    heading.text = options.string("title")
    heading.numberOfLines = 0
    heading.font = .systemFont(ofSize: 18, weight: .medium)
    heading.textColor = color
    heading.accessibilityTraits = .header
    if !time { content.addArrangedSubview(heading) }
    if !options.string("body").isEmpty {
      let note = UILabel()
      note.numberOfLines = 0
      note.text = options.string("body")
      note.textColor = color
      note.font = .systemFont(ofSize: 14)
      content.addArrangedSubview(note)
    }
    if time {
      let columns = UIStackView()
      columns.alignment = .center
      columns.heightAnchor.constraint(equalToConstant: 250).isActive = true
      content.addArrangedSubview(columns)
      for (picker, unit) in [(hours, "时"), (minutes, "分")] {
        picker.delegate = self
        picker.dataSource = self
        picker.accessibilityLabel = unit
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        columns.addArrangedSubview(picker)
        let label = UILabel()
        label.text = unit
        label.font = .systemFont(ofSize: 14)
        label.textColor = color
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        columns.addArrangedSubview(label)
        if picker === hours { columns.setCustomSpacing(10, after: label) }
      }
      hours.widthAnchor.constraint(equalTo: minutes.widthAnchor).isActive = true
      let initial = max(0, min(1499, options["minutes"] as? Int ?? 0))
      hours.selectRow(initial / 60, inComponent: 0, animated: false)
      minutes.selectRow(initial % 60, inComponent: 0, animated: false)
    }
    for row in rows.prefix(4) {
      if urls {
        let source = PlayerURLField(row, options: options)
        source.resize = { [weak self] in self?.setNeedsLayout() }
        sources.append(source)
        content.addArrangedSubview(source)
        continue
      }
      let field = UITextField()
      field.accessibilityLabel = row.string("label")
      field.attributedPlaceholder = NSAttributedString(string: row.string("label"),
        attributes: [.foregroundColor: color.withAlphaComponent(0.54)])
      field.font = .systemFont(ofSize: 15)
      field.borderStyle = .roundedRect
      field.backgroundColor = color.withAlphaComponent(0.07)
      field.textColor = color
      field.text = row.string("value")
      field.autocorrectionType = .no
      field.spellCheckingType = .no
      field.autocapitalizationType = .none
      field.keyboardType = row.flag("url") ? .URL : .default
      field.smartQuotesType = .no
      field.smartDashesType = .no
      field.clearButtonMode = .whileEditing
      field.returnKeyType = .done
      field.addTarget(self, action: #selector(finishEditing), for: .editingDidEndOnExit)
      field.addTarget(self, action: #selector(focusChanged), for: .editingDidBegin)
      field.heightAnchor.constraint(equalToConstant: 42).isActive = true
      fields.append(field)
      content.addArrangedSubview(field)
    }
    let actions = UIStackView()
    actions.spacing = 12
    actions.distribution = .equalSpacing
    actions.addArrangedSubview(UIView())
    let confirm = options["confirm"] as? String ?? (time ? "确认" : "确定")
    for (text, target) in [("取消", #selector(cancel)), (confirm, #selector(accept))] {
      if urls && target == #selector(cancel) { continue }
      let button = UIButton(type: .system)
      button.setTitle(text, for: .normal)
      button.tintColor = target == #selector(cancel) ? options.color("outline", .secondaryLabel) : options.color("accent", .systemBlue)
      button.addTarget(self, action: target, for: .touchUpInside)
      button.widthAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
      button.heightAnchor.constraint(equalToConstant: time ? 48 : 38).isActive = true
      actions.addArrangedSubview(button)
    }
    content.addArrangedSubview(actions)
  }
  required init?(coder: NSCoder) { nil }
  deinit { if let keyboard { NotificationCenter.default.removeObserver(keyboard) } }

  func present(in window: UIWindow) {
    frame = window.bounds
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(self)
    if !fields.isEmpty || !sources.isEmpty {
      keyboard = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification,
        object: nil, queue: .main) { [weak self] note in
          guard let self, let rect = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
          self.obstruction = self.convert(rect, from: nil)
          self.setNeedsLayout()
        }
    }
    setNeedsLayout()
    layoutIfNeeded()
    enter(.dialog)
    let initial: UIView? = time ? hours : ((fields.first as UIView?) ?? sources.first?.editor)
    UIAccessibility.post(notification: .screenChanged, argument: initial ?? self)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    var area = bounds.inset(by: safeAreaInsets)
    if area.intersects(obstruction) && obstruction.width >= area.width * 0.65 {
      area.size.height = max(1, obstruction.minY - area.minY)
    }
    let width = min(max(1, area.width - 80), time ? 320 : 420)
    let inset: CGFloat = time ? 20 : 24
    let inner = max(1, width - inset * 2)
    for source in sources { source.measure(width: inner) }
    let desired = content.systemLayoutSizeFitting(CGSize(width: inner, height: 0),
      withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
    let natural = time ? 320 : max(110, desired.height + 44)
    let height = min(max(1, area.height - (area.height > 160 ? 48 : 0)), natural)
    card.frame = CGRect(x: area.midX - width / 2, y: area.midY - height / 2, width: width, height: height)
    card.contentSize = CGSize(width: width, height: natural)
    content.frame = CGRect(x: inset, y: time ? 6 : 24, width: inner, height: desired.height)
    content.layoutIfNeeded()
    let active: UIView? = fields.first(where: { $0.isFirstResponder }) ?? sources.first(where: { $0.editor.isFirstResponder })
    if let active { card.scrollRectToVisible(active.convert(active.bounds, to: card), animated: false) }
  }

  @objc private func focusChanged() { setNeedsLayout() }
  @objc private func finishEditing() { endEditing(true) }
  override func cancel() { complete(nil) }

  @objc private func accept() {
    guard !fields.contains(where: { $0.markedTextRange != nil }),
          !sources.contains(where: { $0.editor.markedTextRange != nil }) else { return }
    var value: PlayerMap = ["fields": fields.map { $0.text ?? "" } + sources.map { $0.editor.text ?? "" }]
    if time { value["minutes"] = hours.selectedRow(inComponent: 0) * 60 + minutes.selectedRow(inComponent: 0) }
    complete(value)
  }
  private func complete(_ value: PlayerMap?) {
    guard let finish else { return }
    endEditing(true)
    leave { [weak self] in
      self?.finish = nil
      self?.removeFromSuperview()
      finish(value)
    }
  }
  func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }
  func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
    pickerView === hours ? 25 : 60
  }
  func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat { 38 }
  func pickerView(_ pickerView: UIPickerView, attributedTitleForRow row: Int,
                  forComponent component: Int) -> NSAttributedString? {
    NSAttributedString(string: String(format: "%02d", row),
      attributes: [.foregroundColor: options.color("foreground", .label),
                   .font: PlayerIcons.textFont(options, size: 20), .kern: 0.4])
  }
}

private final class PlayerURLField: UIView, UITextViewDelegate {
  let editor = UITextView()
  var resize: (() -> Void)?
  private let label = UILabel()
  private let accent: UIColor
  private let outline: UIColor
  private let border = UIView()
  private lazy var height = heightAnchor.constraint(equalToConstant: 56)

  init(_ row: PlayerMap, options: PlayerMap) {
    accent = options.color("accent", .systemBlue)
    outline = options.color("outline", .secondaryLabel)
    super.init(frame: .zero)
    height.isActive = true
    border.layer.cornerRadius = 4
    border.isUserInteractionEnabled = false
    addSubview(border)
    editor.text = row.string("value")
    editor.textColor = options.color("foreground", .label)
    editor.accessibilityLabel = row.string("label")
    editor.keyboardType = .URL
    editor.delegate = self
    editor.font = PlayerIcons.textFont(options, size: 16)
    editor.textContainer.lineFragmentPadding = 0
    editor.textContainerInset = .zero
    editor.tintColor = accent
    editor.backgroundColor = .clear
    editor.smartDashesType = .no
    editor.smartQuotesType = .no
    editor.autocapitalizationType = .none
    editor.autocorrectionType = .no
    editor.spellCheckingType = .no
    addSubview(editor)
    label.backgroundColor = options.color("background", .systemBackground)
    label.text = " " + row.string("label") + " "
    label.font = PlayerIcons.textFont(options, size: 12)
    label.isAccessibilityElement = false
    addSubview(label)
    let tap = UITapGestureRecognizer(target: self, action: #selector(focus))
    tap.cancelsTouchesInView = false
    addGestureRecognizer(tap)
  }
  required init?(coder: NSCoder) { nil }

  func measure(width: CGFloat) {
    let heightForText = editor.sizeThatFits(CGSize(width: max(1, width - 24), height: .greatestFiniteMagnitude)).height
    let maximum = ceil((editor.font?.lineHeight ?? 20) * 3)
    height.constant = max(56, min(maximum, ceil(heightForText)) + 30)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    border.frame = bounds
    border.layer.borderWidth = editor.isFirstResponder ? 2 : 1
    border.layer.borderColor = (editor.isFirstResponder ? accent : outline).cgColor
    editor.frame = bounds.insetBy(dx: 12, dy: 15)
    label.textColor = editor.isFirstResponder ? accent : outline
    label.sizeToFit()
    label.frame.origin = CGPoint(x: 8, y: -label.bounds.height / 2)
  }

  @objc private func focus() { editor.becomeFirstResponder() }
  func textViewDidChange(_ textView: UITextView) { resize?() }
  func textViewDidBeginEditing(_ textView: UITextView) { setNeedsLayout(); resize?() }
  func textViewDidEndEditing(_ textView: UITextView) { setNeedsLayout() }
}
#endif
