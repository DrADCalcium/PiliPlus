#if os(iOS)
import ImageIO
import UIKit

/// Uses the same 72 px, 33 ms/frame WebP and white alpha mask as PlayerBuffering.
/// Decode once off main, even if the initial mask and controls briefly overlap.
final class PlayerLoading: UIControl {
  private static let frames: [CGImage] = {
    let roots = [Bundle.main.privateFrameworksURL?.appendingPathComponent("App.framework/flutter_assets"),
                 Bundle.main.resourceURL?.appendingPathComponent("flutter_assets")]
    for root in roots.compactMap({ $0 }) {
      let url = root.appendingPathComponent("assets/images/loading.webp")
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { continue }
      let count = CGImageSourceGetCount(source)
      guard count > 1, count <= 100 else { continue }
      let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
      let result = (0..<count).compactMap { CGImageSourceCreateImageAtIndex(source, $0, options) }
      if result.count == count { return result }
    }
    return []
  }()
  private let shade = CAGradientLayer()
  private let icon = CALayer()
  private let image = CALayer()
  private let text = UILabel()
  private let fallback = UIActivityIndicatorView(style: .medium)
  private var preparing = false
  private(set) var frameCount = 0
  var caption: String { text.text ?? "" }

  init() {
    super.init(frame: .zero)
    isHidden = true
    isAccessibilityElement = true
    accessibilityLabel = "加载中"
    accessibilityTraits = .updatesFrequently
    shade.type = .radial
    shade.startPoint = CGPoint(x: 0.5, y: 0.5)
    shade.endPoint = CGPoint(x: 1, y: 1)
    shade.colors = [UIColor.black.withAlphaComponent(0.26).cgColor, UIColor.clear.cgColor]
    layer.addSublayer(shade)
    icon.backgroundColor = UIColor.white.cgColor
    icon.mask = image
    icon.isHidden = true
    layer.addSublayer(icon)
    fallback.color = .white
    fallback.hidesWhenStopped = true
    addSubview(fallback)
    text.textAlignment = .center
    text.textColor = .white
    addSubview(text)
  }

  required init?(coder: NSCoder) { nil }

  func show(_ visible: Bool, seconds: Int? = nil, font: CGFloat = 12) {
    isHidden = !visible
    let label = seconds.map { $0 == 0 ? "加载中..." : PlayerTime.format(Double($0) * 1000) }
    text.font = .systemFont(ofSize: font)
    text.text = label
    accessibilityValue = label
    let size = text.sizeThatFits(CGSize(width: 240, height: 100))
    let height = label == nil ? 0 : ceil(size.height)
    bounds.size = CGSize(width: max(25, ceil(size.width)) + 40, height: 65 + height)
    setNeedsLayout()
    animate()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    animate()
  }

  private func animate() {
    guard !isHidden, window != nil else {
      image.removeAnimation(forKey: "buffer")
      fallback.stopAnimating()
      return
    }
    guard image.animation(forKey: "buffer") == nil, !preparing else { return }
    fallback.startAnimating()
    preparing = true
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let frames = PlayerLoading.frames
      DispatchQueue.main.async {
        guard let self else { return }
        self.preparing = false
        guard !self.isHidden, self.window != nil, !frames.isEmpty else { return }
        self.frameCount = frames.count
        let motion = CAKeyframeAnimation(keyPath: "contents")
        motion.values = frames
        motion.calculationMode = .discrete
        motion.duration = Double(frames.count) * 0.033
        motion.repeatCount = .infinity
        self.icon.isHidden = false
        self.image.add(motion, forKey: "buffer")
        self.fallback.stopAnimating()
      }
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let diameter = min(bounds.width, bounds.height)
    shade.frame = CGRect(x: bounds.midX - diameter / 2, y: bounds.midY - diameter / 2,
                         width: diameter, height: diameter)
    icon.frame = CGRect(x: bounds.midX - 12.5, y: 20, width: 25, height: 25)
    image.frame = icon.bounds
    fallback.center = icon.position
    text.frame = CGRect(x: 0, y: 45, width: bounds.width, height: max(0, bounds.height - 65))
    CATransaction.commit()
  }
}

/// Install over the video before its first layout. Keep the EDR probe edge
/// translucent so Metal presentation can be verified without exposing a frame.
final class PlayerStartupMask: UIView {
  private let cover = UIView()
  let loading = PlayerLoading()
  private var probe = false
  private var edr = false

  init() {
    super.init(frame: .zero)
    isUserInteractionEnabled = false
    isOpaque = false
    cover.backgroundColor = .black
    addSubview(cover)
    addSubview(loading)
  }

  required init?(coder: NSCoder) { nil }

  func update(_ options: [String: Any]) {
    edr = options["edr"] as? Bool == true
    probe = options["probe"] as? Bool == true
    backgroundColor = edr ? UIColor.black.withAlphaComponent(254.0 / 255.0) : .black
    loading.show(true, seconds: options["seconds"] as? Int, font: CGFloat(options.value("font", 12)))
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    let border = 1 / max(1, traitCollection.displayScale)
    if !edr {
      cover.frame = bounds
      cover.layer.mask = nil
    } else if probe {
      cover.frame = bounds.insetBy(dx: border, dy: border)
      cover.layer.mask = nil
    } else {
      cover.frame = bounds
      let path = UIBezierPath(rect: bounds)
      path.append(UIBezierPath(rect: CGRect(x: bounds.maxX - 1, y: 0, width: 1, height: 1)))
      let shape = CAShapeLayer()
      shape.fillRule = .evenOdd
      shape.path = path.cgPath
      cover.layer.mask = shape
    }
    loading.center = CGPoint(x: bounds.midX, y: bounds.midY)
  }
}
#endif
