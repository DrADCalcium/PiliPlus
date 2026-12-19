#if os(iOS)
import UIKit
import Flutter

/// Transient input owned by a single inline/fullscreen player. The original
/// controller keeps drafts and makes the final decision to execute an action.
final class PlayerForm: UIView, UIPickerViewDelegate, UIPickerViewDataSource {
  private let card = UIView()
  private let content = UIStackView()
  private let picker = UIPickerView()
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
    backgroundColor = UIColor.black.withAlphaComponent(0.38)
    let shield = UIControl()
    shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shield.addTarget(self, action: #selector(cancel), for: .touchUpInside)
    addSubview(shield)
    card.layer.cornerRadius = 20
    card.clipsToBounds = true
    card.backgroundColor = options.color("background", .systemBackground)
    addSubview(card)
    content.axis = .vertical
    content.spacing = 14
    card.addSubview(content)
    let color = options.color("foreground", .label)
    let heading = UILabel()
    heading.text = options.string("title")
    heading.numberOfLines = 0
    heading.font = .systemFont(ofSize: 18, weight: .medium)
    heading.textColor = color
    heading.accessibilityTraits = .header
    content.addArrangedSubview(heading)
    if !options.string("body").isEmpty {
      let note = UILabel()
      note.numberOfLines = 0
      note.text = options.string("body")
      note.textColor = color
      note.font = .systemFont(ofSize: 14)
      content.addArrangedSubview(note)
    }
    if time {
      picker.delegate = self
      picker.dataSource = self
      picker.heightAnchor.constraint(equalToConstant: 162).isActive = true
      content.addArrangedSubview(picker)
      let minutes = max(0, min(1499, options["minutes"] as? Int ?? 0))
      picker.selectRow(minutes / 60, inComponent: 0, animated: false)
      picker.selectRow(minutes % 60, inComponent: 1, animated: false)
    }
    for row in (options["fields"] as? [PlayerMap] ?? []).prefix(4) {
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
    for (text, target) in [("取消", #selector(cancel)), (options["confirm"] as? String ?? "确定", #selector(accept))] {
      let button = UIButton(type: .system)
      button.setTitle(text, for: .normal)
      button.tintColor = options.color("accent", .systemBlue)
      button.addTarget(self, action: target, for: .touchUpInside)
      button.widthAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
      button.heightAnchor.constraint(equalToConstant: 38).isActive = true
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
    if !fields.isEmpty {
      keyboard = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification,
        object: nil, queue: .main) { [weak self] note in
          guard let self, let rect = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
          self.obstruction = self.convert(rect, from: nil)
          self.setNeedsLayout()
        }
    }
    setNeedsLayout()
    layoutIfNeeded()
    UIAccessibility.post(notification: .screenChanged, argument: (fields.first as UIView?) ?? self)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    var area = bounds.inset(by: safeAreaInsets)
    if area.intersects(obstruction) && obstruction.width >= area.width * 0.65 {
      area.size.height = max(1, obstruction.minY - area.minY)
    }
    let width = min(max(1, area.width - 30), time ? 320 : 420)
    let desired = content.systemLayoutSizeFitting(CGSize(width: width - 36, height: 0),
      withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
    let height = min(bounds.height, max(110, desired.height + 32))
    let y = max(0, area.midY - height / 2)
    card.frame = CGRect(x: area.midX - width / 2, y: y, width: width, height: height)
    content.frame = card.bounds.insetBy(dx: 18, dy: 16)
    if let current = fields.first(where: { $0.isFirstResponder }) {
      let obscured = current.convert(current.bounds, to: self).maxY + 6 - area.maxY
      if obscured > 0 { card.frame.origin.y -= obscured }
    }
  }

  @objc private func focusChanged() { setNeedsLayout() }
  @objc private func finishEditing() { endEditing(true) }
  @objc func cancel() { complete(nil) }
  override func accessibilityPerformEscape() -> Bool { cancel(); return true }

  @objc private func accept() {
    guard !fields.contains(where: { $0.markedTextRange != nil }) else { return }
    var value: PlayerMap = ["fields": fields.map { $0.text ?? "" }]
    if time { value["minutes"] = picker.selectedRow(inComponent: 0) * 60 + picker.selectedRow(inComponent: 1) }
    complete(value)
  }
  private func complete(_ value: PlayerMap?) {
    guard let finish else { return }
    self.finish = nil
    endEditing(true)
    removeFromSuperview()
    finish(value)
  }
  func numberOfComponents(in pickerView: UIPickerView) -> Int { 2 }
  func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
    component == 0 ? 25 : 60
  }
  func pickerView(_ pickerView: UIPickerView, rowHeightForComponent component: Int) -> CGFloat { 38 }
  func pickerView(_ pickerView: UIPickerView, attributedTitleForRow row: Int,
                  forComponent component: Int) -> NSAttributedString? {
    NSAttributedString(string: String(format: "%02d", row) + (component == 0 ? " 时" : " 分"),
      attributes: [.foregroundColor: options.color("foreground", .label)])
  }
}
#endif
