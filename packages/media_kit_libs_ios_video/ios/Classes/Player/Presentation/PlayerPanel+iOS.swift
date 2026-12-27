#if os(iOS)
import Flutter
import UIKit

/// A panel is scoped to its originating platform view, even when it extends
/// beyond an inline player. It owns no navigation stack or second player.
final class PlayerPanel: UIView, UITableViewDelegate, UITableViewDataSource {
  private let box = UIView()
  private let motion = PlayerPanelMotion()
  private var closing = false
  private var lastBounds = CGRect.zero
  private let title = UILabel()
  private var headerActions = [UIButton]()
  private var footerActions = [UIButton]()
  private let close = UIButton(type: .system)
  private var library: PlayerLibrary?
  private let table = UITableView(frame: .zero, style: .plain)
  private let options: PlayerMap
  private var rows: [PlayerMap]
  private var finish: FlutterResult?
  private let update: (PlayerMap) -> Void
  private var compact: Bool { options.flag("popup") }
  private var theme: PlayerMap { options["theme"] as? PlayerMap ?? [:] }
  private var settings: Bool { !compact && options.string("layout") == "settings" }
  private var sliders: Bool { !compact && options.string("layout") == "sliders" }
  private var choices: Bool { !compact && options.string("layout") == "choices" }
  private var schedule: Bool { !compact && options.string("layout") == "schedule" }
  private var listStyle: Bool { settings || sliders || choices || schedule }
  private let countdown = UILabel()
  private let info = UILabel()
  private weak var notice: UILabel?
  private var groupCells = [Int: UITableViewCell]()
  private var chips = [Int: PlayerOptionChip]()
  private let anchor: CGRect?
  private var menuHeight: CGFloat {
    switch options.string("anchor") {
    case "posterMore": return 48
    case "superChat": return 38
    default: return 35
    }
  }
  private var menuFont: UIFont {
    let size = theme.value("popupSize", 13)
    return PlayerIcons.textFont(theme, size: CGFloat(size))
  }
  private var menuPadding: UIEdgeInsets {
    switch options.string("anchor") {
    case "fit", "speed": return UIEdgeInsets(top: 0, left: 30, bottom: 0, right: 0)
    case "qa" where !theme.flag("live"): return UIEdgeInsets(top: 0, left: 15, bottom: 0, right: 10)
    case "qa": return UIEdgeInsets(top: 0, left: 30, bottom: 0, right: 0)
    default: return UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
    }
  }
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
    shade.backgroundColor = compact ? .clear : UIColor(piliARGB: 0x80000000)
    shade.addTarget(self, action: #selector(cancel), for: .touchUpInside)
    addSubview(shade)
    addSubview(box)
    box.layer.cornerRadius = compact ? 4 : 12
    motion.attach(box, shade: shade, table: table)
    box.clipsToBounds = true
    box.backgroundColor = options.color("background", compact ? UIColor.black.withAlphaComponent(0.8) :
                                        .secondarySystemBackground)
    box.addSubview(table)
    table.rowHeight = UITableView.automaticDimension
    table.estimatedRowHeight = compact ? menuHeight : 48
    table.delegate = self
    table.dataSource = self
    table.backgroundColor = .clear
    table.separatorStyle = .none
    table.contentInsetAdjustmentBehavior = .never
    table.accessibilityIdentifier = "player.panel"
    if compact {
      // Padding belongs to the scrollable child of the Material menu.
      let spacer = CGRect(x: 0, y: 0, width: 1, height: 8)
      table.tableHeaderView = UIView(frame: spacer)
      table.tableFooterView = UIView(frame: spacer)
    } else {
      title.text = options.string("title")
      title.font = listStyle ? PlayerIcons.textFont(theme, size: CGFloat(theme.value("font14", 14))) :
        .systemFont(ofSize: 15, weight: .medium)
      title.textAlignment = listStyle ? .center : .left
      title.textColor = options.color("foreground", .label)
      title.accessibilityTraits = .header
      box.addSubview(title)
      close.setImage(UIImage(systemName: "xmark"), for: .normal)
      close.tintColor = title.textColor
      close.accessibilityLabel = "关闭"
      close.addTarget(self, action: #selector(cancel), for: .touchUpInside)
      box.addSubview(close)
      if listStyle {
        close.isHidden = true
        title.isHidden = settings
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: settings ? 14 : sliders ? 55 : 45))
        if !settings { header.addSubview(title) }
        if schedule {
          countdown.text = rows.first(where: { $0.string("placement") == "countdown" })?.string("note")
          countdown.font = title.font
          countdown.textColor = title.textColor
          countdown.textAlignment = .right
          countdown.adjustsFontSizeToFitWidth = true
          header.addSubview(countdown)
        }
        if rows.contains(where: { $0.string("placement") == "titleInfo" }) {
          if let glyph = theme["info"] as? PlayerMap { PlayerIcons.apply(glyph, to: info) }
          info.textColor = theme.color("outline", .secondaryLabel)
          info.isAccessibilityElement = false
          header.addSubview(info)
          title.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(qualityInfo)))
          title.accessibilityTraits.insert(.button)
          title.accessibilityHint = "画质说明"
        }
        table.tableHeaderView = header
        table.tableFooterView = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: (settings || schedule) ? 14 : 1))
      }
      let slide = UIPanGestureRecognizer(target: self, action: #selector(slide(_:)))
      title.isUserInteractionEnabled = true
      title.addGestureRecognizer(slide)
      for (index,row) in rows.enumerated() where ["header", "footer"].contains(row.string("placement")) {
        let button = UIButton(type: .system)
        button.tag = index
        let header = row.string("placement") == "header"
        button.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.setTitle(row.string("label"), for: .normal)
        button.isEnabled = row["enabled"] as? Bool != false
        button.tintColor = header ? tint : title.textColor
        if header {
          if row["icon"] != nil {
            let icon = UILabel(frame: CGRect(x: 0,y: 0,width: 22,height: 22))
            if PlayerIcons.apply(row,to: icon) {
              let image = UIGraphicsImageRenderer(size: icon.bounds.size).image { _ in icon.drawText(in: icon.bounds) }
              button.setImage(image.withRenderingMode(.alwaysTemplate),for: .normal)
            }
          }
          headerActions.append(button)
        } else {
          button.backgroundColor = row.flag("selected") ? tint : title.textColor.withAlphaComponent(0.07)
          if row.flag("selected") { button.tintColor = .white }
          button.layer.cornerRadius = 17
          footerActions.append(button)
        }
        button.addTarget(self, action: #selector(fixedAction(_:)), for: .touchUpInside)
        box.addSubview(button)
      }
      if options.flag("library") {
        if options.string("kind") == "rank" {
          close.isHidden = true
          title.isHidden = true
        }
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
    } else if let selected = rows.firstIndex(where: { $0.flag("selected") && $0.string("placement").isEmpty }) {
      let path = IndexPath(row: selected, section: 0)
      if let popup = motion.popup {
        table.contentOffset.y = popup.scrollOffset(rowTop: table.rectForRow(at: path).minY)
      } else {
        table.scrollToRow(at: path, at: .middle, animated: false)
      }
    }
    motion.transition(open: true)
    UIAccessibility.post(notification: .screenChanged, argument: compact ? table : title)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if lastBounds != bounds {
      lastBounds = bounds
      motion.resized()
    }
    let safe = bounds.inset(by: safeAreaInsets)
    let portrait = bounds.height > bounds.width
    if compact {
      let font = menuFont
      let width = rows.reduce(CGFloat(112)) { value, row in
        let text = (row.string("label") as NSString).size(withAttributes: [.font:font]).width
        let icon: CGFloat = row["icon"] == nil ? 0 : 25
        return max(value, text + icon + menuPadding.left + menuPadding.right)
      }
      let content = CGSize(width: width, height: CGFloat(rows.count) * menuHeight + 16)
      let popup = PlayerPopupLayout(safe: safe, centerX: bounds.midX, anchor: anchor, content: content)
      motion.popup = popup
      box.frame = popup.surface(PlayerPopupFrame(progress: 1, rows: rows.count))
      table.frame = box.bounds
    } else {
      let limit: CGFloat = options.string("kind") == "rank" ? 450 : 512
      let w = max(1, min(limit, safe.width * (portrait ? 1 : 0.5)) - 24)
      let h = max(1, safe.height * (portrait ? 0.7 : 1) - 24)
      box.frame = CGRect(x: portrait ? safe.midX - w / 2 : safe.maxX - 12 - w,
                         y: safe.maxY - 12 - h, width: w, height: h)
      title.frame = CGRect(x: 14, y: 0, width: max(1, w - 60), height: 45)
      close.frame = CGRect(x: w - 45, y: 0, width: 45, height: 45)
      if let library { library.layout(in: box.bounds, title: title) }
      else if listStyle {
        table.frame = box.bounds
        let gap: CGFloat = info.superview == nil ? 0 : 24
        title.frame = CGRect(x: 14, y: 0, width: max(1, w - 28 - gap), height: 45)
        info.frame = CGRect(x: title.frame.midX + title.intrinsicContentSize.width / 2 + 8,
                            y: 14.5, width: 16, height: 16)
        if schedule {
          let start = min(w - 16, w / 2 + title.intrinsicContentSize.width / 2 + 8)
          countdown.frame = CGRect(x: start, y: 0, width: max(0, w - 16 - start), height: 45)
        }
      } else {
        var right = w - 45
        for button in headerActions.reversed() {
          let width = min(max(44,button.intrinsicContentSize.width + 10),w * 0.45)
          right -= width
          button.frame = CGRect(x: right,y: 0,width: width,height: 45)
        }
        title.frame.size.width = max(0,right - 20)
        let footer: CGFloat = footerActions.isEmpty ? 0 : 58
        let width = max(1,(w - 16) / CGFloat(max(1,footerActions.count)))
        for (index,button) in footerActions.enumerated() {
          button.frame = CGRect(x: 14 + CGFloat(index) * width, y: h - 47, width: max(1,width - 12), height: 36)
        }
        table.frame = CGRect(x: 0, y: 45, width: w, height: max(1, h - 45 - footer))
      }
    }
  }

  func refreshLibrary(_ data: PlayerMap) { library?.refresh(data) }

  func changeNote(_ data: PlayerMap) {
    guard let request = data["request"] as? Int, request == options["request"] as? Int,
          let row = data["index"] as? Int, rows.indices.contains(row), finish != nil else { return }
    rows[row]["note"] = data.string("note")
    if rows[row].string("placement") == "countdown" {
      countdown.text = data.string("note")
      return
    }
    let index = IndexPath(row: row, section: 0)
    if let cell = table.cellForRow(at: index) {
      cell.detailTextLabel?.text = data.string("note")
      cell.setNeedsLayout()
    }
  }

  @objc private func qualityInfo() {
    guard let row = rows.first(where: { $0.string("placement") == "titleInfo" }) else { return }
    notice?.removeFromSuperview()
    let label = UILabel()
    label.font = PlayerIcons.textFont(theme, size: 14)
    label.textColor = .white
    label.backgroundColor = UIColor.black.withAlphaComponent(0.8)
    label.layer.cornerRadius = 8
    label.clipsToBounds = true
    label.textAlignment = .center
    label.text = row.string("note")
    label.numberOfLines = 0
    let width = max(1, min(360, box.bounds.width - 40))
    let size = label.sizeThatFits(CGSize(width: width, height: box.bounds.height))
    label.frame = CGRect(x: (box.bounds.width - width) / 2, y: max(0, (box.bounds.height - size.height - 16) / 2),
                         width: width, height: size.height + 16)
    box.addSubview(label)
    notice = label
    UIAccessibility.post(notification: .announcement, argument: label.text)
    UIView.animate(withDuration: 0.15, delay: 2, options: .allowUserInteraction,
                   animations: { label.alpha = 0 }, completion: { _ in label.removeFromSuperview() })
  }

  #if targetEnvironment(simulator)
  var layoutSample: PlayerMap {
    layoutIfNeeded()
    table.layoutIfNeeded()
    let heights = rows.indices.map { index in
      Double(table.rectForRow(at: IndexPath(row: index, section: 0)).height)
    }
    let indicators = table.visibleCells.compactMap { cell in
      (cell.contentView.viewWithTag(9001) as? PanelSlider)?.indicatorSample()
    }
    if compact {
      let first = table.visibleCells.first as? PlayerMenuCell
      first?.layoutIfNeeded()
      return ["rows": heights, "width": Double(box.bounds.width), "height": Double(box.bounds.height),
              "padding": Double(table.tableHeaderView?.frame.height ?? 0), "offset": Double(table.contentOffset.y),
              "textLeft": Double(first?.textLeft ?? -1), "fontSize": Double(menuFont.pointSize)]
    }
    return ["header": Double(table.tableHeaderView?.bounds.height ?? 0), "indicators": indicators,
            "rows": heights, "groups": groupCells.count, "info": info.superview != nil,
            "close": !close.isHidden, "title": !title.isHidden,
            "chips": chips.keys.sorted(), "countdown": countdown.text ?? ""]
  }

  func tabSample(_ values: PlayerMap) -> PlayerMap? { library?.tabSample(values) }

  func exerciseSchedule() -> PlayerMap {
    guard schedule, let last = chips.keys.max(), let selected = chips[last],
          let control = table.visibleCells.compactMap({ $0.accessoryView as? PlayerToggle }).first else { return [:] }
    selected.sendActions(for: .touchUpInside)
    selected.sendActions(for: .touchUpInside)
    control.toggle()
    let on = control.isOn
    control.toggle()
    let restored = control.isOn
    table.reloadData()
    table.layoutIfNeeded()
    return ["selected": chips.keys.filter { rows[$0].flag("value") }.sorted(),
            "on": on, "restored": restored, "width": Double(control.bounds.width)]
  }
  #endif

  @objc private func fixedAction(_ button: UIButton) { complete(index: button.tag) }

  @objc func cancel() { complete(index: -1) }
  override func accessibilityPerformEscape() -> Bool { cancel(); return true }
  @objc private func slide(_ gesture: UIPanGestureRecognizer) {
    if motion.drag(gesture) { cancel() }
  }

  private func complete(index: Int, phase: String = "tap") {
    finishOnce(["index":index, "phase":phase, "offset":table.contentOffset.y])
  }

  private func finishOnce(_ result: PlayerMap) {
    guard finish != nil, !closing else { return }
    closing = true
    box.isUserInteractionEnabled = false
    motion.transition(open: false) { [weak self] in self?.resolve(result) }
  }

  /// Navigation, disposal and a replacement panel require synchronous
  /// cancellation. An in-flight dismissal cannot clear its successor.
  func tearDown() { resolve(["index": -1, "phase": "tap", "offset": table.contentOffset.y]) }

  private func resolve(_ value: PlayerMap) {
    guard let finish else { return }
    self.finish = nil
    motion.invalidate()
    removeFromSuperview()
    finish(value)
  }

  func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

  func tableView(_ tableView: UITableView, heightForRowAt path: IndexPath) -> CGFloat {
    let item = rows[path.row]
    if !item.string("placement").isEmpty { return 0 }
    if compact { return menuHeight }
    if !item.string("chipGroup").isEmpty {
      if path.row > 0 && rows[path.row - 1].string("chipGroup") == item.string("chipGroup") { return 0 }
      return settings ? 32 : schedule ? 37 : 72
    }
    if item.flag("slider") {
      // 16 + 12 + 16 pt slider band under a text row or a 24 pt reset button.
      return sliders ? (item["reset"] == nil ? 64 : 68) : 76
    }
    if settings || choices || schedule { return item.string("note").isEmpty ? 48 : 64 }
    if item.flag("multiline") { return UITableView.automaticDimension }
    return item.string("note").isEmpty ? 45 : 58
  }

  func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
    let row = rows[path.row]
    if compact {
      let cell = tableView.dequeueReusableCell(withIdentifier: "popup") as? PlayerMenuCell ??
        PlayerMenuCell(style: .default, reuseIdentifier: "popup")
      cell.configure(row, index: path.row, padding: menuPadding, font: menuFont,
                     foreground: options.color("foreground", .white), theme: theme)
      return cell
    }
    if !row.string("chipGroup").isEmpty {
      return chipRow(path.row)
    }
    let fixed = row.flag("slider") || row.flag("toggle")
    let item = fixed ? String(path.row) : (row.flag("long") ? "hold" : "regular")
    let cell = tableView.dequeueReusableCell(withIdentifier: item) ??
      UITableViewCell(style: .subtitle, reuseIdentifier: item)
    let enabled = row["enabled"] as? Bool != false
    let selected = row.flag("selected")
    let foreground = options.color("foreground", .label)
    cell.accessibilityIdentifier = "player.option.\(path.row)"
    cell.backgroundColor = selected && !choices && !schedule ? tint.withAlphaComponent(0.12) : .clear
    if listStyle {
      cell.preservesSuperviewLayoutMargins = false
      let inset: CGFloat = choices ? 20 : 16
      cell.layoutMargins = UIEdgeInsets(top: 0, left: inset, bottom: 0, right: inset)
    }
    cell.accessibilityTraits = selected ? [.button, .selected] : .button
    cell.isUserInteractionEnabled = enabled
    cell.selectionStyle = enabled ? .default : .none
    cell.tintColor = tint
    cell.textLabel?.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("font14", 14)))
    cell.textLabel?.text = row.string("label")
    cell.textLabel?.textColor = enabled ? (selected && !choices && !schedule ? tint : foreground) : foreground.withAlphaComponent(0.38)
    cell.textLabel?.numberOfLines = row.flag("multiline") ? 0 : 1
    cell.detailTextLabel?.text = row.string("note")
    cell.detailTextLabel?.textColor = foreground.withAlphaComponent(0.68)
    cell.detailTextLabel?.numberOfLines = row.flag("multiline") ? 0 : 2
    cell.detailTextLabel?.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("font12", 12)))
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
      label.textColor = theme.color("variant", foreground)
      if PlayerIcons.apply(row, to: label) {
        cell.imageView?.image = UIGraphicsImageRenderer(size: label.bounds.size).image { _ in
          label.drawText(in: label.bounds)
        }
      }
    }
    cell.accessoryType = selected ? .checkmark : (row.flag("detail") ? .disclosureIndicator : .none)
    if !fixed { cell.accessoryView = nil }
    if choices || schedule {
      cell.accessoryType = .none
      let trailing = UILabel()
      trailing.textColor = theme.color("variant", foreground)
      var glyph = theme["done"] as? PlayerMap ?? [:]
      if schedule { glyph["size"] = 20 }
      if selected, PlayerIcons.apply(glyph, to: trailing) {
        trailing.textColor = tint
      } else {
        trailing.text = row.string("trailing")
        trailing.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("font12", 12)))
      }
      trailing.sizeToFit()
      cell.accessoryView = row.flag("toggle") || (trailing.text ?? "").isEmpty ? nil : trailing
    }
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
        if row["check"] != nil {
          let button = UIButton(type: .custom)
          button.frame = CGRect(x: 0,y: 0,width: 36,height: 36)
          button.tag = path.row
          button.accessibilityLabel = row.string("label")
          button.addTarget(self, action: #selector(check(_:)), for: .touchUpInside)
          configureCheck(button, row)
          cell.accessoryView = button
        } else if cell.accessoryView == nil {
          let control = PlayerToggle(on: row.flag("value"), accent: tint, theme: theme,
                                     scale: schedule ? 0.8 : 1)
          control.tag = path.row
          control.accessibilityLabel = row.string("label")
          control.isEnabled = enabled
          control.addTarget(self, action: #selector(toggled(_:)), for: .valueChanged)
          cell.accessoryView = control
        }
      } else {
        cell.textLabel?.text = nil
        cell.detailTextLabel?.text = nil
        if cell.contentView.viewWithTag(9001) == nil {
          let slider = PanelSlider(row, foreground: foreground, accent: tint, theme: theme)
          if path.row > 0, rows[path.row - 1].string("placement") == "sliderAction" {
            slider.link(rows[path.row - 1].string("label")) { [weak self] in
              self?.complete(index: path.row - 1)
            }
          }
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

  private func chipRow(_ start: Int) -> UITableViewCell {
    if let existing = groupCells[start] { return existing }
    let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
    cell.backgroundColor = .clear
    cell.selectionStyle = .none
    let group = rows[start].string("chipGroup")
    if start > 0 && rows[start - 1].string("chipGroup") == group { return cell }
    let inset: CGFloat = schedule ? 18 : settings ? 16 : 14
    let compactLine = settings || schedule
    let gap: CGFloat = schedule ? 12 : 10
    let line = UIScrollView(frame: CGRect(x: inset, y: schedule ? 5 : settings ? 0 : 20,
                                      width: max(1, cell.bounds.width - 2 * inset),
                                      height: compactLine ? 32 : 52))
    line.autoresizingMask = [.flexibleWidth]
    line.showsHorizontalScrollIndicator = false
    var x: CGFloat = 0
    if !settings {
      let header = UILabel()
      header.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("font14", 14)))
      header.text = group
      header.textColor = options.color("foreground", .label)
      if schedule {
        header.sizeToFit()
        header.frame = CGRect(x: 0, y: 0, width: header.bounds.width, height: 32)
        x = header.frame.maxX + gap
        line.addSubview(header)
      } else {
        header.frame = CGRect(x: inset, y: 0, width: line.bounds.width, height: 20)
        header.autoresizingMask = [.flexibleWidth]
        cell.contentView.addSubview(header)
      }
    }
    for index in start..<rows.count {
      var row = rows[index]
      if row.string("chipGroup") != group { break }
      let chip = PlayerOptionChip(type: .custom)
      let title = row.string("label")
      chip.setTitle(compactLine ? " \(title) " : title, for: .normal)
      chip.titleLabel?.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("textSize", 13)))
      if row["icon"] != nil {
        let icon = UILabel(frame: CGRect(x: 0, y: 0, width: 13, height: 13))
        row["size"] = 13
        if PlayerIcons.apply(row, to: icon) {
          let image = UIGraphicsImageRenderer(size: icon.bounds.size).image { _ in icon.drawText(in: icon.bounds) }
          chip.setImage(image.withRenderingMode(.alwaysTemplate), for: .normal)
        }
      }
      let width = ceil(chip.intrinsicContentSize.width) + 28
      chip.frame = CGRect(x: x, y: compactLine ? 0 : 10, width: width, height: 32)
      chip.layer.cornerRadius = 16
      chip.layer.borderWidth = 1
      chip.accessibilityIdentifier = "player.option.\(index)"
      chip.accessibilityLabel = title
      chip.accessibilityHint = row.string("note")
      chip.isEnabled = row["enabled"] as? Bool != false
      chip.alpha = chip.isEnabled ? 1 : 0.38
      chip.tag = index
      styleChip(chip)
      chip.addTarget(self, action: #selector(tapChip(_:)), for: .touchUpInside)
      line.addSubview(chip)
      chips[index] = chip
      x += width + gap
    }
    line.contentSize = CGSize(width: max(0, x - gap), height: line.bounds.height)
    cell.contentView.addSubview(line)
    groupCells[start] = cell
    return cell
  }

  private func styleChip(_ button: UIButton) {
    let selected = rows[button.tag].flag("value")
    let fill = theme.color("container", tint.withAlphaComponent(0.25))
    button.layer.borderColor = (selected ? UIColor.clear : fill).cgColor
    button.backgroundColor = selected ? fill : .clear
    let text = selected ? theme.color("onContainer", tint) : theme.color("outline", .secondaryLabel)
    button.tintColor = text
    button.setTitleColor(text, for: .normal)
    button.accessibilityTraits = selected ? [.button, .selected] : .button
  }

  @objc private func tapChip(_ button: UIButton) {
    guard !closing, rows.indices.contains(button.tag), rows[button.tag]["enabled"] as? Bool != false else { return }
    let value = !rows[button.tag].flag("value")
    if schedule {
      guard value else { return }
      for (index, chip) in chips where index != button.tag {
        rows[index]["value"] = false
        styleChip(chip)
      }
    }
    rows[button.tag]["value"] = value
    styleChip(button)
    update(["index": button.tag, "value": value, "ended": true])
  }

  private func configureCheck(_ button: UIButton, _ row: PlayerMap) {
    let active = row.flag("value")
    let icon = row[active ? "check":"empty"] as? PlayerMap ?? [:]
    let text = UILabel()
    let ok = PlayerIcons.apply(icon, to: text)
    button.titleLabel?.font = text.font
    button.setTitle(ok ? text.text : (active ? "☑" : "☐"), for: .normal)
    button.setTitleColor(active ? tint : options.color("foreground", .label).withAlphaComponent(0.6), for: .normal)
    button.accessibilityTraits = active ? [.button,.selected] : .button
  }

  @objc private func check(_ button: UIButton) {
    let i = button.tag
    guard rows.indices.contains(i), rows[i]["enabled"] as? Bool != false else { return }
    let value = !rows[i].flag("value")
    rows[i]["value"] = value
    configureCheck(button, rows[i])
    update(["index":i, "value":value, "ended":true])
  }

  @objc private func toggled(_ control: PlayerToggle) {
    guard !closing, rows.indices.contains(control.tag) else { return }
    rows[control.tag]["value"] = control.isOn
    update(["index":control.tag, "value":control.isOn, "ended":true])
  }

  @objc private func hold(_ sender: UILongPressGestureRecognizer) {
    if sender.state == .began, let cell = sender.view as? UITableViewCell,
       let index = table.indexPath(for: cell)?.row { complete(index: index, phase: "hold") }
  }

  func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
    tableView.deselectRow(at: path, animated: true)
    let row = rows[path.row]
    guard !closing, row["enabled"] as? Bool != false, row.string("placement").isEmpty else { return }
    if choices && row.flag("selected") && !row.flag("allowReselect") { return }
    if let box = tableView.cellForRow(at: path)?.accessoryView as? UIButton {
      check(box)
    } else if let toggle = tableView.cellForRow(at: path)?.accessoryView as? PlayerToggle {
      toggle.toggle()
    } else if !rows[path.row].flag("slider"), rows[path.row].string("chipGroup").isEmpty,
              rows[path.row]["tappable"] as? Bool != false {
      complete(index: path.row)
    }
  }
}

private final class PlayerMenuCell: UITableViewCell {
  private let icon = UILabel()
  private let label = UILabel()
  private let ink = PlayerInk()
  private var padding = UIEdgeInsets.zero
  private var splash = UIColor.clear
  #if targetEnvironment(simulator)
  var textLeft: CGFloat { label.frame.minX }
  #endif

  override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
    super.init(style: style, reuseIdentifier: reuseIdentifier)
    selectionStyle = .none
    isAccessibilityElement = true
    icon.textAlignment = .center
    contentView.addSubview(icon)
    contentView.addSubview(label)
  }
  required init?(coder: NSCoder) { nil }

  func configure(_ row: PlayerMap, index: Int, padding: UIEdgeInsets, font: UIFont,
                 foreground: UIColor, theme: PlayerMap) {
    self.padding = padding
    let enabled = row["enabled"] as? Bool != false
    let selected = row.flag("selected")
    accessibilityIdentifier = "player.option.\(index)"
    accessibilityLabel = row.string("label")
    accessibilityTraits = selected ? [.button, .selected] : .button
    if !enabled { accessibilityTraits.insert(.notEnabled) }
    isUserInteractionEnabled = enabled
    backgroundColor = selected ? theme.color("highlight", .white.withAlphaComponent(0.1)) : .clear
    splash = theme.color("splash", .white.withAlphaComponent(0.16))
    label.text = row.string("label")
    label.font = font
    label.textColor = enabled ? foreground : foreground.withAlphaComponent(98.0 / 255)
    icon.isHidden = row["icon"] == nil
    if !icon.isHidden {
      var glyph = row
      glyph["size"] = 17
      PlayerIcons.apply(glyph, to: icon)
      icon.textColor = foreground
    }
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let area = contentView.bounds.inset(by: padding)
    let gap: CGFloat = icon.isHidden ? 0 : 25
    icon.frame = CGRect(x: area.minX, y: area.midY - 8.5, width: 17, height: 17)
    label.frame = CGRect(x: area.minX + gap, y: area.minY, width: max(0, area.width - gap), height: area.height)
  }

  override func setHighlighted(_ highlighted: Bool, animated: Bool) {
    super.setHighlighted(highlighted, animated: animated)
    let area = contentView.bounds
    if highlighted && isUserInteractionEnabled {
      ink.begin(in: contentView, at: CGPoint(x: area.midX, y: area.midY), radius: 0, color: splash)
    } else { ink.end() }
  }
}

private final class PanelSlider: UIView {
  private let name = UILabel()
  private let control: PlayerSettingSlider
  private let reset = UIButton(type: .system)
  private let data: PlayerMap
  var changed: ((Double,Bool) -> Void)?

  init(_ row: PlayerMap, foreground: UIColor, accent: UIColor, theme: PlayerMap) {
    data = row
    control = PlayerSettingSlider(row, accent: accent, theme: theme)
    super.init(frame: .zero)
    name.font = PlayerIcons.textFont(theme, size: CGFloat(theme.value("font14", 14)))
    name.textColor = foreground
    control.changed = { [weak self] value, ended in
      self?.label()
      self?.changed?(value, ended)
    }
    let icon = UILabel()
    if let glyph = theme["refresh"] as? PlayerMap, PlayerIcons.apply(glyph, to: icon) {
      reset.titleLabel?.font = icon.font
      reset.setTitle(icon.text, for: .normal)
    } else {
      reset.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
    }
    reset.setTitleColor(theme.color("outline", foreground), for: .normal)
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

  private var action: UIButton?
  func link(_ text: String, handler: @escaping () -> Void) {
    let button = UIButton(type: .system)
    button.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
    button.titleLabel?.adjustsFontSizeToFitWidth = true
    button.setTitle(text, for: .normal)
    button.setTitleColor(control.tintColor, for: .normal)
    button.addAction(UIAction { _ in handler() }, for: .touchUpInside)
    addSubview(button)
    action = button
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let w = bounds.width
    let link = min(ceil(action?.intrinsicContentSize.width ?? 0), w * 0.42)
    let height: CGFloat = reset.isHidden ? 20 : 24
    name.frame = CGRect(x: 14, y: 0, width: max(0, w - 28 - link - (reset.isHidden ? 0 : 32)), height: height)
    name.adjustsFontSizeToFitWidth = true
    action?.frame = CGRect(x: w - 14 - link, y: 0, width: link, height: height)
    reset.frame = CGRect(x: w - 38, y: 0, width: 24, height: 24)
    control.frame = CGRect(x: 20, y: height, width: max(0, w - 40), height: max(1, bounds.height - height))
  }

  private func label() {
    let digits = max(0, min(3, data["digits"] as? Int ?? 1))
    let value = String(format: "%.*f", digits, control.value * data.value("factor", 1))
    let unit = data.string("unit")
    name.text = data.string("label") + " " + value + unit + data.string("suffix")
    control.describe(value + unit, indicator: value + (data["indicatorUnit"] as? String ?? unit))
  }

  @objc private func defaults() { control.setValue(data.value("reset"), ended: true) }

  #if targetEnvironment(simulator)
  func indicatorSample() -> PlayerMap {
    layoutIfNeeded()
    return control.indicatorSample()
  }
  #endif
}
#endif
