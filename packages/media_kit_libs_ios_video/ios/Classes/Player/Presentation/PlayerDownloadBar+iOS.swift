#if os(iOS)
import UIKit

/// Popups change the selection for the current sheet only. Starting a
/// download is a separate row action and is never implied by a menu change.
final class PlayerDownloadBar {
  private let header = UIView()
  private let footer = UIView()
  private let quality = UIButton(type: .system)
  private let audio = UIButton(type: .system)
  private let captions = UIButton(type: .custom)
  private let network = UILabel()
  private var actions = [UIButton]()
  private let update: (PlayerMap) -> Void
  private let foreground: UIColor
  private let accent: UIColor
  private var cacheCaptions = false

  init(box: UIView, values: PlayerMap, tools: [PlayerMap], foreground: UIColor, accent: UIColor,
       update: @escaping (PlayerMap) -> Void, tool: @escaping (Int) -> Void) {
    self.update = update
    self.foreground = foreground
    self.accent = accent
    box.addSubview(header)
    box.addSubview(footer)
    for button in [quality,audio] {
      button.tintColor = foreground
      button.titleLabel?.font = .systemFont(ofSize: 13)
      button.titleLabel?.adjustsFontSizeToFitWidth = true
      button.titleLabel?.minimumScaleFactor = 0.65
      button.showsMenuAsPrimaryAction = true
      header.addSubview(button)
    }
    captions.accessibilityLabel = "缓存字幕/分段"
    captions.addAction(UIAction { [weak self] _ in
      guard let self else { return }
      self.update(["library":"download","action":"captions","index":self.cacheCaptions ? 0 : 1])
    },for:.touchUpInside)
    header.addSubview(captions)
    network.textAlignment = .center
    network.isAccessibilityElement = true
    network.textColor = accent
    header.addSubview(network)
    footer.backgroundColor = foreground.withAlphaComponent(0.045)
    for (i,item) in tools.enumerated() {
      let button = UIButton(type: .system)
      button.setTitle(item.string("label"),for:.normal)
      button.tintColor = foreground
      button.addAction(UIAction { _ in tool(i) }, for:.touchUpInside)
      footer.addSubview(button)
      actions.append(button)
    }
    configure(values)
  }

  func layout(_ bounds: CGRect, table: UITableView) {
    let w = max(1,bounds.width - 45)
    let h = min(50,bounds.height * 0.28)
    header.frame = CGRect(x: 0,y: 0,width: w,height: 45)
    let half = max(0, (w - 69) / 2)
    quality.frame = CGRect(x: 3,y: 0,width: half,height: 45)
    audio.frame = CGRect(x: 3+half,y: 0,width: half,height: 45)
    captions.frame = CGRect(x: w - 64,y: 4,width: 36,height: 36)
    network.frame = CGRect(x: w - 27,y: 0,width: 24,height: 45)
    footer.frame = CGRect(x: 0,y: bounds.maxY - h,width: bounds.width,height: h)
    let buttonWidth = bounds.width / CGFloat(max(actions.count,1))
    for (i,button) in actions.enumerated() {
      button.frame = CGRect(x: CGFloat(i) * buttonWidth,y: 0,width: buttonWidth,height: h)
    }
    table.frame = CGRect(x: 0,y: 45,width: bounds.width,height: max(1,bounds.height - 45 - h))
  }

  func configure(_ data: PlayerMap) {
    for (button,field,title) in [(quality,"quality","画质"),(audio,"audio","音质")] {
      let values = data[field] as? [String] ?? []
      let index = data[field + "Index"] as? Int ?? -1
      let text = values.indices.contains(index) ? values[index] : data.string(field + "Title")
      button.setTitle("\(title) \(text) ▾",for:.normal)
      button.menu = UIMenu(title: title, children: values.enumerated().map { i, name in
        UIAction(title: name, state: i == index ? .on : .off) { [weak self] _ in
          self?.update(["library":"download","action":field,"index":i])
        }
      })
    }
    cacheCaptions = data.flag("captions")
    let icon = UILabel()
    PlayerIcons.apply(data["captionIcon"] as? PlayerMap ?? [:],to:icon)
    captions.titleLabel?.font = icon.font
    captions.setTitle(icon.text,for:.normal)
    captions.setTitleColor(foreground.withAlphaComponent(cacheCaptions ? 1 : 0.5),for:.normal)
    captions.accessibilityTraits = cacheCaptions ? [.selected,.button] : .button
    network.accessibilityLabel = data.flag("wifi") ? "无线局域网":"移动网络"
    PlayerIcons.apply(data["network"] as? PlayerMap ?? [:],to:network)
  }
}
#endif
