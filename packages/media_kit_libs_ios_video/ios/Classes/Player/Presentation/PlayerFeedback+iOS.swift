#if os(iOS)
import UIKit

/// A single tooltip per player. The original Tooltip paints in the window
/// overlay, so an inline player's lower controls can display it below the video.
final class PlayerTooltip {
  private let label = UILabel()
  private weak var source: UIView?
  private var dismissal: DispatchWorkItem?
  private var serial = 0
  var font: UIFont = .systemFont(ofSize: 14)

  init() {
    label.isUserInteractionEnabled = false
    label.isAccessibilityElement = false
    label.textColor = .white
    label.textAlignment = .center
    label.numberOfLines = 0
    label.backgroundColor = UIColor(piliARGB: 0xe6616161)
    label.layer.cornerRadius = 4
    label.clipsToBounds = true
  }

  func show(_ button: UIView) {
    guard let window = button.window, let text = button.accessibilityLabel, !text.isEmpty else { return }
    dismiss()
    source = button
    label.font = font
    label.text = text
    let center = button.convert(CGPoint(x: button.bounds.midX, y: button.bounds.midY), to: window)
    let size = label.sizeThatFits(CGSize(width: max(1, window.bounds.width - 52),
                                        height: .greatestFiniteMagnitude))
    let box = CGSize(width: ceil(size.width) + 32, height: max(32, ceil(size.height) + 8))
    let origin = PlayerBarGeometry.tooltipOrigin(in: window.bounds.size, size: box, anchor: center)
    label.frame = CGRect(origin: origin, size: box)
    window.addSubview(label)
    guard !UIAccessibility.isReduceMotionEnabled else { return }
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 0
    fade.toValue = 1
    fade.duration = 0.15
    fade.timingFunction = .init(controlPoints: 0.4, 0, 0.2, 1)
    label.layer.add(fade, forKey: "tooltip")
  }

  func scheduleDismissal(_ button: UIView, hover: Bool) {
    guard source === button else { return }
    dismissal?.cancel()
    let token = serial
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.serial == token else { return }
      if UIAccessibility.isReduceMotionEnabled { self.dismiss(); return }
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = self.label.layer.presentation()?.opacity ?? 1
      fade.toValue = 0
      fade.duration = 0.075
      fade.timingFunction = .init(controlPoints: 0.8, 0, 0.6, 1)
      fade.fillMode = .forwards
      fade.isRemovedOnCompletion = false
      CATransaction.begin()
      CATransaction.setCompletionBlock { [weak self] in
        guard let self, self.serial == token else { return }
        self.dismiss()
      }
      self.label.layer.add(fade, forKey: "tooltip")
      CATransaction.commit()
    }
    dismissal = work
    DispatchQueue.main.asyncAfter(deadline: .now() + (hover ? 0.1 : 1.5), execute: work)
  }

  func dismiss(from button: UIView? = nil) {
    if let button, source !== button { return }
    guard label.superview != nil else { return }
    serial &+= 1
    dismissal?.cancel()
    dismissal = nil
    source = nil
    label.layer.removeAnimation(forKey: "tooltip")
    label.removeFromSuperview()
  }

  #if targetEnvironment(simulator)
  var sample: PlayerMap {
    ["label": label.superview == nil ? "" : label.text ?? "", "height": Double(label.bounds.height),
     "passThrough": !label.isUserInteractionEnabled, "window": label.superview is UIWindow]
  }
  #endif
}

/// Mirrors the independent AnimatedOpacity children in PLVideoPlayer. The
/// labels stay mounted until the fade completes, including a reversed drag.
final class PlayerFeedback: UIView {
  enum Kind { case speed, seek, volume, brightness, cancel }
  private let kind: Kind
  private let icon = UILabel()
  private let text = UILabel()
  private let slash = UILabel()
  private let total = UILabel()
  private var visible = false
  private var generation = 0
  private var timeout: DispatchWorkItem?
  private var isLevel: Bool { kind == .volume || kind == .brightness }
  private var size = CGSize.zero

  init(_ kind: Kind) {
    self.kind = kind
    super.init(frame: .zero)
    isHidden = true
    alpha = 0
    isUserInteractionEnabled = false
    backgroundColor = UIColor(piliARGB: 0x88000000)
    clipsToBounds = true
    for label in [icon, text, slash, total] {
      label.textColor = .white
      label.textAlignment = .center
      label.isHidden = true
      addSubview(label)
    }
    slash.text = "/"
  }
  required init?(coder: NSCoder) { nil }

  func cancelSeek(_ fields: PlayerMap) {
    timeout?.cancel()
    backgroundColor = fields.color("cancelBackground", UIColor(piliARGB: 0x88000000))
    text.textColor = fields.color("restoreForeground")
    display("松开手指，取消进退", font: CGFloat(fields.value("restoreFont", 14)))
    let hide = DispatchWorkItem { [weak self] in self?.setVisible(false) }
    timeout = hide
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: hide)
  }

  func display(_ value: String, font: CGFloat, glyph: PlayerMap? = nil, duration: String? = nil) {
    if !value.isEmpty {
      let hasIcon = glyph.map { PlayerIcons.apply($0, to: icon) } ?? false
      let iconSize = hasIcon ? CGFloat(glyph?.value("size") ?? 20) : 0
      icon.isHidden = !hasIcon
      slash.isHidden = duration == nil
      total.isHidden = duration == nil
      total.text = duration
      text.text = value
      text.isHidden = false
      let horizontal: CGFloat = isLevel || kind == .cancel ? 8 : kind == .seek ? 10 : 6
      let vertical: CGFloat = kind == .cancel ? 4 : isLevel ? 5 : kind == .seek ? 8 : 6
      let line = max(iconSize, (font * 1.43).rounded())
      let height = line + vertical * 2
      layer.cornerRadius = kind == .cancel ? 6 : min(height / 2, kind == .speed ? 16 : 64)
      var x = horizontal
      if hasIcon {
        icon.frame = CGRect(x: x, y: (height - iconSize) / 2, width: iconSize, height: iconSize)
        x += iconSize + 2
      }
      for label in [text, slash, total] where !label.isHidden {
        label.font = .systemFont(ofSize: font)
        let width = ceil(label.intrinsicContentSize.width)
        label.frame = CGRect(x: x, y: vertical, width: width, height: line)
        x += width + 2
      }
      size = CGSize(width: x - 2 + horizontal, height: height)
      superview?.setNeedsLayout()
    }
    setVisible(!value.isEmpty)
  }

  func place(in rect: CGRect, full: Bool) {
    guard !isHidden else { return }
    let y = isLevel || kind == .cancel ? rect.midY - size.height / 2 : size.height * (full ? 1.2 : 0.8)
    frame = CGRect(x: rect.midX - size.width / 2, y: y, width: size.width, height: size.height)
  }

  private func setVisible(_ next: Bool) {
    guard next != visible else { return }
    visible = next
    generation &+= 1
    let token = generation
    let from = layer.presentation()?.opacity ?? Float(alpha)
    layer.removeAnimation(forKey: "fade")
    isHidden = false
    alpha = next ? 1 : 0
    guard window != nil, !UIAccessibility.isReduceMotionEnabled, !(isLevel && next) else {
      isHidden = !next
      return
    }
    CATransaction.begin()
    CATransaction.setCompletionBlock { [weak self] in
      guard let self, self.generation == token, !self.visible else { return }
      self.isHidden = true
    }
    let animation = CABasicAnimation(keyPath: "opacity")
    animation.fromValue = from
    animation.toValue = Float(alpha)
    animation.timingFunction = .init(controlPoints: 0.42, 0, 0.58, 1)
    animation.duration = kind == .cancel ? 0.2 : PlayerMotion.hint
    layer.add(animation, forKey: "fade")
    CATransaction.commit()
  }
}

final class PlayerSkipIndicator: UIView {
  private let gradient = CAGradientLayer()
  private let glyph = UILabel()
  private let label = UILabel()
  private let ink = PlayerInk()
  private var forward = true

  init() {
    super.init(frame: .zero)
    isHidden = true
    isUserInteractionEnabled = false
    gradient.colors = [UIColor(piliARGB: 0x00767676).cgColor, UIColor(piliARGB: 0x88767676).cgColor]
    layer.addSublayer(gradient)
    for item in [glyph, label] {
      item.textAlignment = .center
      item.textColor = .white
      addSubview(item)
    }
  }
  required init?(coder: NSCoder) { nil }

  func show(forward: Bool, seconds: Int, fields: PlayerMap, font: CGFloat, touch: CGPoint?) {
    self.forward = forward
    label.font = .systemFont(ofSize: font)
    label.text = (forward ? "快进" : "快退") + "\(seconds)秒"
    if isHidden {
      PlayerIcons.apply(fields, to: glyph)
      gradient.startPoint = CGPoint(x: forward ? 0 : 1, y: 0.5)
      gradient.endPoint = CGPoint(x: forward ? 1 : 0, y: 0.5)
      isHidden = false
      if !UIAccessibility.isReduceMotionEnabled {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = PlayerMotion.skipIn
        fade.timingFunction = .init(name: .linear)
        layer.add(fade, forKey: "mount")
      }
    } else if let touch {
      ink.begin(in: self, at: convert(touch, from: superview), radius: 0,
                color: UIColor(piliARGB: 0x44767676))
      ink.end()
    }
    setNeedsLayout()
  }

  func place(in rect: CGRect) {
    let width = rect.width / 3
    frame = CGRect(x: forward ? rect.maxX - width : 0, y: 0, width: width, height: rect.height)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let height = (label.font.pointSize * 1.43).rounded()
    let start = bounds.midY - (32 + height) / 2
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    gradient.frame = bounds
    CATransaction.commit()
    glyph.frame = CGRect(x: bounds.midX - 12, y: start, width: 24, height: 24)
    label.frame = CGRect(x: 0, y: start + 32, width: bounds.width, height: height)
  }
}
#endif
