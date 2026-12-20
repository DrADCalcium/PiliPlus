#if os(iOS)
import UIKit

/// The overlay is transparent to touches outside the actual prompts.
final class PlayerPrompts: UIView {
  private var choices = [UIButton]()
  private var skips = [UIButton]()
  private var revision = 0
  private var full = false
  private var visible = false
  private var insets = UIEdgeInsets.zero
  private let emit: (String, PlayerMap) -> Void
  var count: Int { choices.count + skips.count }

  init(emit: @escaping (String, PlayerMap) -> Void) {
    self.emit = emit
    super.init(frame: .zero)
  }
  required init?(coder: NSCoder) { nil }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    if isHidden || count == 0 { return false }
    return subviews.contains { !$0.isHidden && $0.isUserInteractionEnabled && $0.frame.contains(point) }
  }

  func show(_ data: PlayerMap) {
    revision = data["revision"] as? Int ?? 0
    subviews.forEach { $0.removeFromSuperview() }
    func make(_ item: PlayerMap) -> UIButton {
      let button = UIButton(type: .custom)
      let dismissible = item.flag("dismiss")
      button.backgroundColor = data.color("background", .secondarySystemBackground)
      button.layer.cornerRadius = 6
      button.tag = item["index"] as? Int ?? -1
      button.setTitle(item.string("label"), for: .normal)
      button.setTitleColor(data.color("foreground", .label), for: .normal)
      button.titleLabel?.numberOfLines = 0
      button.titleLabel?.textAlignment = .center
      button.titleLabel?.font = .systemFont(ofSize: CGFloat(data.value("font",14)))
      button.contentEdgeInsets = dismissible ? UIEdgeInsets(top: 4,left: 8,bottom: 4,right: 8)
                                            : UIEdgeInsets(top: 10,left: 15,bottom: 10,right: 15)
      button.addTarget(self, action: #selector(tap(_:)), for: .touchUpInside)
      if dismissible {
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(dismiss(_:)))
        swipe.direction = .left
        button.addGestureRecognizer(swipe)
      }
      addSubview(button)
      return button
    }
    skips = (data["skips"] as? [PlayerMap] ?? []).map(make)
    choices = (data["choices"] as? [PlayerMap] ?? []).map(make)
    setNeedsLayout()
  }

  func setControls(visible: Bool, locked: Bool, full: Bool, insets: UIEdgeInsets) {
    isHidden = locked
    if self.visible == visible && self.full == full && self.insets == insets { return }
    self.visible = visible
    self.full = full
    self.insets = insets
    setNeedsLayout()
  }

  private func act(_ sender: UIButton, dismiss: Bool) {
    guard sender.superview === self, !isHidden, sender.isEnabled else { return }
    if choices.contains(sender) { choices.forEach { $0.isEnabled = false } }
    sender.isEnabled = false
    emit("prompt",["revision":revision,"index":sender.tag,"dismiss":dismiss])
  }

  @objc private func tap(_ button: UIButton) { act(button,dismiss: false) }
  @objc private func dismiss(_ sender: UISwipeGestureRecognizer) {
    if let button = sender.view as? UIButton { act(button,dismiss: true) }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard count > 0 else { return }
    let safe = bounds.inset(by: insets)
    let width = max(1, safe.width - 32)
    let left = safe.minX + 16
    var y = safe.maxY - (full ? max(75,safe.height * 0.25) : 75)
    for chip in skips {
      let w = min(width, 120 * (chip.titleLabel?.font.pointSize ?? 14) / 14)
      let size = chip.sizeThatFits(CGSize(width: w,height: 500))
      y -= size.height
      chip.frame = CGRect(x: left,y: y,width: min(w,size.width),height: size.height)
      y -= 5
    }
    let end = safe.maxY - (visible ? 75 : 16)
    var rows = [[UIButton]]()
    var x: CGFloat = 0
    for button in choices {
      var size = button.sizeThatFits(CGSize(width: width, height: 500))
      size.width = min(width, size.width)
      if rows.isEmpty || x + size.width > width {
        rows.append([])
        x = 0
      }
      rows[rows.count - 1].append(button)
      button.frame = CGRect(origin: CGPoint(x: x, y: 0),size: size)
      x += size.width + 25
    }
    y = end
    for row in rows.reversed() {
      let start = left + max(0, (width - (row.last?.frame.maxX ?? width)) / 2)
      let h = row.map { $0.bounds.height }.max() ?? 0
      y -= h
      for button in row {
        button.frame.origin.x += start
        button.frame.origin.y = y + (h - button.bounds.height) / 2
      }
      y -= 10
    }
  }
}
#endif
