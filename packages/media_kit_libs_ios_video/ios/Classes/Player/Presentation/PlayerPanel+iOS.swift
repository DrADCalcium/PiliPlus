#if os(iOS)
import Flutter
import UIKit

/// A panel is scoped to its originating platform view, even when it extends
/// beyond an inline player. It owns no navigation stack or second player.
final class PlayerPanel: UIView, UITableViewDelegate, UITableViewDataSource {
  private let box = UIView()
  private let title = UILabel()
  private let close = UIButton(type: .system)
  private var library: PlayerLibrary?
  private let table = UITableView(frame: .zero, style: .plain)
  private let options: PlayerMap
  private var rows: [PlayerMap]
  private var finish: FlutterResult?
  private let update: (PlayerMap) -> Void
  private var compact: Bool { options.flag("popup") }
  private let anchor: CGRect?
  private var tint: UIColor { options.color("accent", .systemBlue) }

  init(options: PlayerMap, anchor: CGRect?, update: @escaping (PlayerMap) -> Void, result: @escaping FlutterResult) {
    self.options = options
    self.anchor = anchor
    self.update = update
    self.finish = result
    self.rows = options["rows"] as? [PlayerMap] ?? []
    super.init(frame: .zero)
    accessibilityViewIsModal = true
    let shade = UIControl()
    shade.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shade.backgroundColor = compact ? .clear : UIColor.black.withAlphaComponent(0.36)
    shade.addTarget(self, action: #selector(cancel), for: .touchUpInside)
    addSubview(shade)
    addSubview(box)
    box.layer.cornerRadius = compact ? 6 : 12
    box.clipsToBounds = true
    box.backgroundColor = compact ? UIColor.black.withAlphaComponent(0.8) :
      options.color("background", .secondarySystemBackground)
    box.addSubview(table)
    table.rowHeight = UITableView.automaticDimension
    table.estimatedRowHeight = compact ? 35 : 48
    table.delegate = self
    table.dataSource = self
    table.backgroundColor = .clear
    table.separatorStyle = .none
    table.contentInsetAdjustmentBehavior = .never
    table.accessibilityIdentifier = "player.panel"
    if !compact {
      title.text = options.string("title")
      title.font = .systemFont(ofSize: 15, weight: .medium)
      title.textColor = options.color("foreground", .label)
      title.accessibilityTraits = .header
      box.addSubview(title)
      close.setImage(UIImage(systemName: "xmark"), for: .normal)
      close.tintColor = title.textColor
      close.accessibilityLabel = "关闭"
      close.addTarget(self, action: #selector(cancel), for: .touchUpInside)
      box.addSubview(close)
      let slide = UIPanGestureRecognizer(target: self, action: #selector(slide(_:)))
      title.isUserInteractionEnabled = true
      title.addGestureRecognizer(slide)
      if options.flag("library") {
        let browser = PlayerLibrary(options: options, table: table, box: box, update: update)
        browser.finish = { [weak self] reply in self?.finishOnce(reply) }
        library = browser
      }
    }
  }
  required init?(coder: NSCoder) { nil }

  func present(in window: UIWindow) {
    frame = window.bounds
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(self)
    setNeedsLayout()
    layoutIfNeeded()
    table.reloadData()
    table.layoutIfNeeded()
    if let library {
      library.start()
    } else if let offset = options["offset"] as? NSNumber {
      table.contentOffset.y = max(0, min(CGFloat(offset.doubleValue), table.contentSize.height - table.bounds.height))
    } else if let selected = rows.firstIndex(where: { $0.flag("selected") }) {
      table.scrollToRow(at: IndexPath(row: selected, section: 0), at: .middle, animated: false)
    }
    if !compact {
      let portrait = bounds.height > bounds.width
      box.transform = CGAffineTransform(translationX: portrait ? 0 : bounds.width - box.frame.minX,
                                        y: portrait ? bounds.height - box.frame.minY : 0)
    }
    alpha = 0
    UIView.animate(withDuration: compact ? 0.12 : 0.35, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
      self.box.transform = .identity
      self.alpha = 1
    }
    UIAccessibility.post(notification: .screenChanged, argument: compact ? table : title)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let safe = bounds.inset(by: safeAreaInsets)
    let portrait = bounds.height > bounds.width
    if compact {
      let font = UIFont.systemFont(ofSize: 13)
      let width = rows.reduce(CGFloat(112)) { value, row in
        max(value, ceil((row.string("label") as NSString).size(withAttributes: [.font:font]).width) + 52)
      }
      let w = max(1, min(safe.width - 16, width))
      let h = max(1, min(safe.height - 16, CGFloat(rows.count) * 35 + 16))
      let center = anchor ?? CGRect(x: safe.midX, y: safe.midY, width: 0, height: 0)
      box.frame = CGRect(x: min(safe.maxX - 8 - w, max(safe.minX + 8, center.midX - w / 2)),
                         y: min(safe.maxY - 8 - h, max(safe.minY + 8, center.midY - h / 2)), width: w, height: h)
      table.frame = box.bounds.insetBy(dx: 0, dy: 8)
    } else {
      let w = max(1, min(512, safe.width * (portrait ? 1 : 0.5)) - 24)
      let h = max(1, safe.height * (portrait ? 0.7 : 1) - 24)
      box.frame = CGRect(x: portrait ? safe.midX - w / 2 : safe.maxX - 12 - w,
                         y: safe.maxY - 12 - h, width: w, height: h)
      title.frame = CGRect(x: 14, y: 0, width: max(1, w - 60), height: 45)
      close.frame = CGRect(x: w - 45, y: 0, width: 45, height: 45)
      if let library { library.layout(in: box.bounds, title: title) }
      else { table.frame = CGRect(x: 0, y: 45, width: w, height: max(1, h - 45)) }
    }
  }

  func refreshLibrary(_ data: PlayerMap) { library?.refresh(data) }

  func changeNote(_ data: PlayerMap) {
    guard let request = data["request"] as? Int, request == options["request"] as? Int,
          let row = data["index"] as? Int, rows.indices.contains(row), finish != nil else { return }
    rows[row]["note"] = data.string("note")
    let index = IndexPath(row: row, section: 0)
    if let cell = table.cellForRow(at: index) {
      cell.detailTextLabel?.text = data.string("note")
      cell.setNeedsLayout()
    }
  }

  @objc func cancel() { complete(index: -1) }
  override func accessibilityPerformEscape() -> Bool { cancel(); return true }
  @objc private func slide(_ gesture: UIPanGestureRecognizer) {
    let move = gesture.translation(in: self)
    let amount = bounds.height > bounds.width ? move.y : move.x
    if gesture.state == .ended && amount > 38 { cancel() }
  }

  private func complete(index: Int, phase: String = "tap") {
    finishOnce(["index":index, "phase":phase, "offset":table.contentOffset.y])
  }

  private func finishOnce(_ result: PlayerMap) {
    guard let finish else { return }
    self.finish = nil
    removeFromSuperview()
    finish(result)
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

  func tableView(_ tableView: UITableView, heightForRowAt path: IndexPath) -> CGFloat {
    let item = rows[path.row]
    if compact { return 35 }
    if item.flag("slider") { return 76 }
    if item.flag("multiline") { return UITableView.automaticDimension }
    return item.string("note").isEmpty ? 45 : 58
  }

  func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
    let row = rows[path.row]
    let fixed = row.flag("slider") || row.flag("toggle")
    let item = fixed ? String(path.row) : (row.flag("long") ? "hold" : "regular")
    let cell = tableView.dequeueReusableCell(withIdentifier: item) ??
      UITableViewCell(style: .subtitle, reuseIdentifier: item)
    let enabled = row["enabled"] as? Bool != false
    let selected = row.flag("selected")
    let foreground: UIColor = compact ? .white : options.color("foreground", .label)
    cell.accessibilityIdentifier = "player.option.\(path.row)"
    cell.backgroundColor = selected ? tint.withAlphaComponent(0.12) : .clear
    cell.isUserInteractionEnabled = enabled
    cell.selectionStyle = enabled ? .default : .none
    cell.tintColor = tint
    cell.textLabel?.font = .systemFont(ofSize: compact ? 13 : 14)
    cell.textLabel?.text = row.string("label")
    cell.textLabel?.textColor = enabled ? (selected ? tint : foreground) : foreground.withAlphaComponent(0.45)
    cell.textLabel?.numberOfLines = row.flag("multiline") ? 0 : 1
    cell.detailTextLabel?.text = row.string("note")
    cell.detailTextLabel?.textColor = foreground.withAlphaComponent(0.68)
    cell.detailTextLabel?.numberOfLines = row.flag("multiline") ? 0 : 2
    cell.detailTextLabel?.font = .systemFont(ofSize: 12)
    cell.imageView?.image = nil
    if row["dot"] != nil {
      let dot = row.color("dot")
      cell.imageView?.image = UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).image { context in
        context.cgContext.setFillColor(dot.cgColor)
        context.cgContext.fillEllipse(in: CGRect(x: 1,y: 1,width: 10,height: 10))
      }
    } else if row["icon"] != nil {
      let label = UILabel(frame: CGRect(x: 0, y: 0, width: 25, height: 25))
      label.textAlignment = .center
      label.textColor = foreground
      if PlayerIcons.apply(row, to: label) {
        cell.imageView?.image = UIGraphicsImageRenderer(size: label.bounds.size).image { _ in
          label.drawText(in: label.bounds)
        }
      }
    }
    cell.accessoryType = selected ? .checkmark : (row.flag("detail") ? .disclosureIndicator : .none)
    if !fixed { cell.accessoryView = nil }
    if let actions = row["buttons"] as? [PlayerMap], !actions.isEmpty {
      let bar = UIView(frame: CGRect(x: 0, y: 0, width: CGFloat(actions.count) * 36, height: 36))
      for (i, item) in actions.enumerated() {
        let button = UIButton(type: .custom)
        button.frame = CGRect(x: CGFloat(i) * 36, y: 0, width: 36, height: 36)
        let text = UILabel()
        let icon = PlayerIcons.apply(item, to: text)
        button.titleLabel?.font = text.font
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.setTitle(icon ? text.text : item.string("label"), for: .normal)
        button.setTitleColor(foreground, for: .normal)
        button.setTitleColor(tint, for: .highlighted)
        button.setTitleColor(foreground.withAlphaComponent(0.35), for: .disabled)
        button.isEnabled = item["enabled"] as? Bool != false
        button.accessibilityLabel = item.string("label")
        button.addAction(UIAction { [weak self] _ in
          guard let self else { return }
          self.finishOnce(["index":path.row,"button":i,"phase":"button","offset":self.table.contentOffset.y])
        }, for: .touchUpInside)
        bar.addSubview(button)
      }
      cell.accessoryView = bar
      if !row.flag("tappable") { cell.selectionStyle = .none }
    } else if row.flag("slider") || row.flag("toggle") {
      cell.selectionStyle = .none
      if row.flag("toggle") {
        if cell.accessoryView == nil {
          let control = UISwitch()
          control.tag = path.row
          control.onTintColor = tint
          control.isOn = row.flag("value")
          control.addTarget(self, action: #selector(toggled(_:)), for: .valueChanged)
          cell.accessoryView = control
        }
      } else {
        cell.textLabel?.text = nil
        cell.detailTextLabel?.text = nil
        if cell.contentView.viewWithTag(9001) == nil {
          let slider = PanelSlider(row, foreground: foreground, accent: tint)
          slider.tag = 9001
          slider.frame = cell.contentView.bounds
          slider.autoresizingMask = [.flexibleWidth, .flexibleHeight]
          slider.changed = { [weak self] value, ended in
            self?.update(["index":path.row,"value":value,"ended":ended])
          }
          cell.contentView.addSubview(slider)
        }
      }
    }
    if row.flag("long") && cell.gestureRecognizers?.contains(where: { $0 is UILongPressGestureRecognizer }) != true {
      let hold = UILongPressGestureRecognizer(target: self, action: #selector(hold(_:)))
      cell.addGestureRecognizer(hold)
    }
    return cell
  }

  @objc private func toggled(_ control: UISwitch) {
    update(["index":control.tag, "value":control.isOn, "ended":true])
  }

  @objc private func hold(_ sender: UILongPressGestureRecognizer) {
    if sender.state == .began, let cell = sender.view as? UITableViewCell,
       let index = table.indexPath(for: cell)?.row { complete(index: index, phase: "hold") }
  }

  func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
    tableView.deselectRow(at: path, animated: true)
    if let toggle = tableView.cellForRow(at: path)?.accessoryView as? UISwitch {
      toggle.setOn(!toggle.isOn, animated: true)
      toggled(toggle)
    } else if !rows[path.row].flag("slider"), rows[path.row]["tappable"] as? Bool != false {
      complete(index: path.row)
    }
  }
}

private final class PanelSlider: UIView {
  private let name = UILabel()
  private let control = UISlider()
  private let reset = UIButton(type: .system)
  private let data: PlayerMap
  var changed: ((Double,Bool) -> Void)?

  init(_ row: PlayerMap, foreground: UIColor, accent: UIColor) {
    data = row
    super.init(frame: .zero)
    name.font = .systemFont(ofSize: 14)
    name.textColor = foreground
    control.minimumValue = Float(row.value("min"))
    control.maximumValue = Float(row.value("max",1))
    control.value = Float(row.value("value"))
    control.accessibilityLabel = row.string("label")
    control.minimumTrackTintColor = accent
    control.addTarget(self, action: #selector(slid), for: .valueChanged)
    control.addTarget(self, action: #selector(done), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    reset.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
    reset.accessibilityLabel = "恢复默认值"
    reset.tintColor = foreground
    reset.isHidden = row["reset"] == nil
    reset.addTarget(self, action: #selector(defaults), for: .touchUpInside)
    addSubview(name)
    addSubview(control)
    addSubview(reset)
    label()
  }
  required init?(coder: NSCoder) { nil }

  override func layoutSubviews() {
    super.layoutSubviews()
    name.frame = CGRect(x: 16, y: 0, width: max(0, bounds.width - 60), height: 34)
    reset.frame = CGRect(x: bounds.width - 46, y: 0, width: 40, height: 34)
    control.frame = CGRect(x: 18, y: 34, width: max(0, bounds.width - 36), height: 32)
  }

  private func label() {
    let digits = max(0, min(3, data["digits"] as? Int ?? 1))
    let value = String(format: "%.*f", digits, Double(control.value) * data.value("factor",1))
    name.text = data.string("label") + "  " + value + data.string("unit")
  }
  @objc private func defaults() { control.value = Float(data.value("reset")); done() }
  @objc private func slid() { report(false) }
  @objc private func done() { report(true) }
  private func report(_ ended: Bool) {
    let step = data.value("step")
    let base = data.value("min")
    var value = Double(control.value)
    if step > 0 { value = base + ((value - base) / step).rounded() * step }
    control.value = Float(value)
    label()
    changed?(value,ended)
  }
}
#endif
