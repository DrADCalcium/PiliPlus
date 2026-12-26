#if os(iOS)
import Flutter
import UIKit

/// Coin selection uses the existing app artwork. A valid affirmative result
/// is delivered once, after the animation. Closing at any earlier point
/// cancels the pending result, including when the video changes.
final class PlayerCoins: PlayerModal {
  private let data: PlayerMap
  private let update: (String, PlayerMap) -> Void
  private var finish: FlutterResult?
  private var images = [String: UIImage]()
  private let stage = UIView()
  private let box = [UIImageView(),UIImageView()]
  private let coin = [UIImageView(),UIImageView()]
  private let left = UIButton(type: .custom)
  private let right = UIButton(type: .custom)
  private let character = UIButton(type: .custom)
  private let balance = UILabel()
  private let like = UIButton(type: .custom)
  private let close = UIButton(type: .custom)
  private let effect = UIImageView()
  var artworkCount: Int { images.count }
  private var count = 1
  private var page: CGFloat = 0
  private var dragPage: CGFloat?
  private var didDrag = false
  private var withLike = false
  private var paying = false
  private var two: Bool { data.flag("two") }
  private var enabled: Bool { data.flag(count == 1 ? "oneEnabled":"twoEnabled") }

  init(_ data: PlayerMap, update: @escaping (String, PlayerMap) -> Void, finish: @escaping FlutterResult) {
    self.data = data
    self.update = update
    self.finish = finish
    super.init(frame: .zero)
    accessibilityViewIsModal = true
    let roots = [Bundle.main.privateFrameworksURL?.appendingPathComponent("App.framework/flutter_assets"),
                 Bundle.main.resourceURL?.appendingPathComponent("flutter_assets")].compactMap { $0 }
    for (key, path) in data["images"] as? [String:String] ?? [:] {
      guard path.hasPrefix("assets/images/paycoins/"), !path.contains(".."), path.hasSuffix(".png") else { continue }
      for root in roots {
        if let image = UIImage(contentsOfFile: root.appendingPathComponent(path).path) {
          images[key] = image
          break
        }
      }
    }
    let shade = UIControl()
    shade.backgroundColor = UIColor(piliARGB: 0x80000000)
    shade.autoresizingMask = [.flexibleWidth,.flexibleHeight]
    shade.addTarget(self, action: #selector(cancel), for: .touchUpInside)
    addSubview(shade)
    addSubview(stage)
    stage.clipsToBounds = false
    for i in 0..<2 {
      for view in [box[i],coin[i]] {
        stage.addSubview(view)
        view.isHidden = i > 0 && !two
        view.contentMode = .scaleAspectFit
      }
      let allowed = data.flag(i == 0 ? "oneEnabled" : "twoEnabled")
      box[i].image = artwork(images["box"], enabled: allowed)
      coin[i].image = artwork(images[i == 0 ? "one" : "two"], enabled: allowed)
    }
    for (button,name,action) in [
      (left,"一枚硬币",#selector(selectSingleCoin)), (right,"两枚硬币",#selector(selectDoubleCoin)),
      (character,"投币",#selector(pay)), (like,"同时点赞",#selector(toggleLike)), (close,"关闭",#selector(cancel))
    ] {
      stage.addSubview(button)
      button.addTarget(self, action: action, for: .touchUpInside)
      button.imageView?.contentMode = .scaleAspectFit
      button.accessibilityLabel = name
    }
    let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
    stage.addGestureRecognizer(pan)
    balance.font = .systemFont(ofSize: 13)
    balance.textColor = .white
    balance.textAlignment = .center
    balance.adjustsFontSizeToFitWidth = true
    balance.text = data.string("text")
    stage.addSubview(balance)
    effect.contentMode = .scaleAspectFit
    effect.animationImages = (1...3).compactMap { images["effect\($0)"] }
    effect.animationDuration = 0.05
    effect.animationRepeatCount = 1
    stage.insertSubview(effect, at: 0)
    left.isHidden = !two
    right.isHidden = !two
    close.setImage(images["close"] ?? UIImage(systemName: "xmark.circle"), for: .normal)
    close.tintColor = .white
    withLike = data.flag("like")
    refreshLike()
    select(1,animated: false)
  }
  required init?(coder: NSCoder) { nil }

  private func artwork(_ image: UIImage?, enabled: Bool) -> UIImage? {
    guard let image, !enabled else { return image }
    let format = UIGraphicsImageRendererFormat()
    format.scale = image.scale
    return UIGraphicsImageRenderer(size: image.size, format: format).image { context in
      let rect = CGRect(origin: .zero, size: image.size)
      image.draw(in: rect)
      UIColor(piliARGB: 0x66000000).setFill()
      context.cgContext.setBlendMode(.sourceAtop)
      context.cgContext.fill(rect)
    }
  }

  func present(in window: UIWindow) {
    frame = window.bounds
    autoresizingMask = [.flexibleWidth,.flexibleHeight]
    window.addSubview(self)
    enter(.coins)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard !paying else { return }
    let safe = bounds.inset(by: safeAreaInsets)
    let portrait = safe.height > safe.width
    let width = portrait ? safe.width : min(525,safe.width * 0.6)
    let gap: CGFloat = portrait ? 25 : 10
    let available = max(1,safe.height - (portrait ? 50 : 10))
    let textHeight: CGFloat = data.string("text").isEmpty ? 0 : 27
    let total: CGFloat = 100 + gap + 155 + textHeight + 40
    let ratio = min(1,available / total)
    stage.transform = .identity
    stage.bounds = CGRect(x: 0,y: 0,width: width / ratio,height: total)
    stage.center = CGPoint(x: safe.midX, y: safe.minY + available - total * ratio / 2)
    stage.transform = CGAffineTransform(scaleX: ratio, y: ratio)
    let w = stage.bounds.width
    for index in 0..<2 {
      let distance = CGFloat(index) - page
      let size: CGFloat = 70 + 30 * (1 - abs(distance))
      let x = w / 2 + distance * max(1, w - 56) * 0.30
      box[index].bounds.size = CGSize(width: size,height: size)
      coin[index].bounds.size = CGSize(width: size / 2,height: size / 2)
      box[index].center = CGPoint(x: x,y: 50)
      coin[index].center = box[index].center
    }
    left.frame = CGRect(x: 0,y: 28,width: 40,height: 44)
    right.frame = CGRect(x: w - 40,y: 28,width: 40,height: 44)
    left.imageView?.bounds.size = CGSize(width: 16, height: 28)
    right.imageView?.bounds.size = CGSize(width: 16, height: 28)
    character.frame = CGRect(x: w / 2 - 55,y: 100 + gap,width: 110,height: 155)
    balance.frame = CGRect(x: 12,y: character.frame.maxY + 6,width: w - 24,height: textHeight)
    like.frame = CGRect(x: 8,y: total - 40,width: min(114,w / 2 - 32),height: 40)
    close.frame = CGRect(x: w / 2 - 15,y: total - 35,width: 30,height: 30)
    effect.frame = stage.bounds
  }

  private func refreshLike() {
    let glyph = data[withLike ? "checked" : "empty"] as? PlayerMap ?? [:]
    let icon = UILabel()
    let loaded = PlayerIcons.apply(glyph, to: icon)
    let text = NSMutableAttributedString(string: loaded ? (icon.text ?? "") : (withLike ? "☑":"☐"),
      attributes:[.font:icon.font as Any,.foregroundColor:UIColor.white])
    text.append(NSAttributedString(string:" 同时点赞",attributes:[
      .font:UIFont.systemFont(ofSize:14),.foregroundColor:UIColor.white]))
    like.setAttributedTitle(text,for: .normal)
    like.accessibilityTraits = withLike ? [.button,.selected] : .button
  }
  @objc private func toggleLike() {
    guard !paying else { return }
    withLike.toggle()
    refreshLike()
    update("coinLike",["value":withLike])
  }

  private func select(_ value: Int, animated: Bool = true) {
    guard !paying, value == 1 || two else { return }
    let changed = count != value
    count = value
    page = CGFloat(count - 1)
    left.isEnabled = count > 1
    right.isEnabled = count < 2
    left.setImage(images[count == 1 ? "leftOff":"left"] ?? UIImage(systemName:"chevron.left"),for:.normal)
    right.setImage(images[count == 1 ? "right":"rightOff"] ?? UIImage(systemName:"chevron.right"),for:.normal)
    let label = enabled ? "投\(count)枚硬币" : "无法投\(count)枚硬币"
    let art = images[enabled ? (count == 1 ? "single":"double"):"insufficient"]
    character.setImage(art, for: .normal)
    character.setTitle(art == nil ? label : nil, for: .normal)
    character.accessibilityLabel = label
    character.isEnabled = enabled
    setNeedsLayout()
    if animated && !UIAccessibility.isReduceMotionEnabled {
      let curve = UICubicTimingParameters(controlPoint1: CGPoint(x: 0.25, y: 0.1),
                                          controlPoint2: CGPoint(x: 0.25, y: 1))
      let slide = UIViewPropertyAnimator(duration: 0.2, timingParameters: curve)
      slide.addAnimations { self.layoutIfNeeded() }
      slide.isUserInteractionEnabled = true
      slide.startAnimation()
      if changed {
        let bounce = CAKeyframeAnimation(keyPath: "transform.scale")
        bounce.values = [1, 1.1, 1]
        bounce.duration = 0.1
        character.layer.add(bounce, forKey: "select")
      }
    }
  }
  @objc private func selectSingleCoin() { select(1) }
  @objc private func selectDoubleCoin() { select(2) }

  @objc private func drag(_ gesture: UIPanGestureRecognizer) {
    guard !paying, !dismissing else { return }
    let distance = gesture.translation(in: stage)
    let end = gesture.location(in: stage)
    let start = CGPoint(x: end.x - distance.x, y: end.y - distance.y)
    if gesture.state == .began {
      didDrag = false
      dragPage = two && start.y <= 100 ? CGFloat(count - 1) : nil
    }
    if let origin = dragPage {
      let span = max(1, (stage.bounds.width - 56) * 0.3)
      if gesture.state == .changed {
        page = min(1, max(0, origin - distance.x / span))
        setNeedsLayout()
      } else if gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed {
        dragPage = nil
        let next = gesture.state == .ended ? page - gesture.velocity(in: stage).x * 0.1 / span : origin
        select(next > 0.5 ? 2 : 1)
      }
      return
    }
    guard !didDrag, gesture.state == .changed || gesture.state == .ended else { return }
    if two && abs(distance.x) >= 20 && abs(distance.x) > abs(distance.y) {
      didDrag = true
      select(distance.x < 0 ? 2 : 1)
    } else if distance.y <= -20 && character.frame.contains(start) {
      didDrag = true
      pay()
    }
  }

  #if targetEnvironment(simulator)
  func pageSample() -> PlayerMap {
    layoutIfNeeded()
    let before = box.map { Double($0.bounds.width) }
    select(2)
    layoutIfNeeded()
    return ["before": before, "after": box.map { Double($0.bounds.width) },
            "enabled": character.isEnabled, "count": count]
  }
  #endif

  @objc private func pay() {
    guard !paying, !dismissing, finish != nil, enabled else { return }
    layoutIfNeeded()
    paying = true
    left.isHidden = true
    right.isHidden = true
    let index = count - 1
    let token = coin[index]
    let target = box[index]
    coin[1 - index].isHidden = true
    box[1 - index].isHidden = true
    character.layer.removeAnimation(forKey: "select")
    let reduced = UIAccessibility.isReduceMotionEnabled
    // Match the two 50 ms jumps, then the 300 ms token animation:
    // a 2-height lift during the first 2/3 and a fade in the last 1/3.
    UIView.animateKeyframes(withDuration: reduced ? 0 : 0.4, delay: 0, options: [.calculationModeLinear]) {
      UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.125) {
        self.character.transform = CGAffineTransform(translationX: 0, y: -0.2 * self.character.bounds.height)
      }
      UIView.addKeyframe(withRelativeStartTime: 0.125, relativeDuration: 0.125) {
        self.character.transform = .identity
      }
      UIView.addKeyframe(withRelativeStartTime: 0.25, relativeDuration: 0.125) {
        target.transform = CGAffineTransform(translationX: 0, y: -0.2 * target.bounds.height)
      }
      UIView.addKeyframe(withRelativeStartTime: 0.375, relativeDuration: 0.125) { target.transform = .identity }
      UIView.addKeyframe(withRelativeStartTime: 0.25, relativeDuration: 0.5) {
        token.transform = CGAffineTransform(translationX: 0, y: -2 * token.bounds.height)
      }
      UIView.addKeyframe(withRelativeStartTime: 0.75, relativeDuration: 0.25) { token.alpha = 0 }
    } completion: { [weak self] completed in
      guard let self, self.finish != nil, !self.dismissing else { return }
      if completed { self.complete(["count": self.count, "like": self.withLike]) }
      else { self.cancel() }
    }
    if count == 2 && !reduced {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
        guard let self, self.finish != nil, !self.dismissing else { return }
        self.effect.startAnimating()
      }
    }
  }

  override func cancel() { complete(nil) }
  private func complete(_ value: PlayerMap?) {
    guard let finish else { return }
    effect.stopAnimating()
    leave { [weak self] in
      self?.finish = nil
      self?.removeFromSuperview()
      finish(value)
    }
  }
}
#endif
