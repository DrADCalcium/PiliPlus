#if os(iOS)
import Flutter
import UIKit

/// Coin selection uses the existing app artwork. A valid affirmative result
/// is delivered once, after the animation. Closing at any earlier point
/// cancels the pending result, including when the video changes.
final class PlayerCoins: UIView {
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
    shade.backgroundColor = UIColor.black.withAlphaComponent(0.54)
    shade.autoresizingMask = [.flexibleWidth,.flexibleHeight]
    shade.addTarget(self, action: #selector(cancel), for: .touchUpInside)
    addSubview(shade)
    addSubview(stage)
    stage.clipsToBounds = true
    for i in 0..<2 {
      for view in [box[i],coin[i]] {
        stage.addSubview(view)
        view.isHidden = i > 0 && !two
        view.contentMode = .scaleAspectFit
      }
      box[i].image = images["box"]
      coin[i].image = images[i == 0 ? "one" : "two"]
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
    stage.addSubview(effect)
    left.isHidden = !two
    right.isHidden = !two
    close.setImage(images["close"] ?? UIImage(systemName: "xmark.circle"), for: .normal)
    close.tintColor = .white
    withLike = data.flag("like")
    refreshLike()
    select(1,animated: false)
  }
  required init?(coder: NSCoder) { nil }

  func present(in window: UIWindow) {
    frame = window.bounds
    autoresizingMask = [.flexibleWidth,.flexibleHeight]
    window.addSubview(self)
    alpha = 0
    UIView.animate(withDuration: 0.225) { self.alpha = 1 }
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
      let selected = count == index + 1
      let size: CGFloat = selected ? 100 : 70
      let x = w / 2 + CGFloat(index - (count - 1)) * (w - 56) * 0.30
      box[index].bounds.size = CGSize(width: size,height: size)
      coin[index].bounds.size = CGSize(width: size / 2,height: size / 2)
      box[index].center = CGPoint(x: x,y: 50)
      coin[index].center = box[index].center
      box[index].alpha = selected ? 1 : 0.6
      coin[index].alpha = box[index].alpha
    }
    left.frame = CGRect(x: 6,y: 28,width: 40,height: 44)
    right.frame = CGRect(x: w - 46,y: 28,width: 40,height: 44)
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
    count = value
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
    if animated {
      UIView.animate(withDuration: 0.2) { self.layoutIfNeeded() }
    }
  }
  @objc private func selectSingleCoin() { select(1) }
  @objc private func selectDoubleCoin() { select(2) }

  @objc private func drag(_ gesture: UIPanGestureRecognizer) {
    guard gesture.state == .ended, !paying else { return }
    let distance = gesture.translation(in: stage)
    if abs(distance.x) > abs(distance.y) && abs(distance.x) >= 20 {
      select(distance.x < 0 ? 2 : 1)
    } else if distance.y <= -20 {
      let end = gesture.location(in: stage)
      if character.frame.contains(CGPoint(x: end.x - distance.x,y: end.y - distance.y)) { pay() }
    }
  }

  @objc private func pay() {
    guard !paying, finish != nil, enabled else { return }
    paying = true
    let token = coin[count - 1]
    UIView.animateKeyframes(withDuration: 0.40, delay: 0, options: []) {
      UIView.addKeyframe(withRelativeStartTime: 0,relativeDuration: 0.125) {
        self.character.transform = CGAffineTransform(translationX: 0,y: -31)
      }
      UIView.addKeyframe(withRelativeStartTime: 0.125,relativeDuration: 0.125) { self.character.transform = .identity }
      UIView.addKeyframe(withRelativeStartTime: 0.25,relativeDuration: 0.5) {
        token.transform = CGAffineTransform(translationX: 0,y: -100)
      }
      UIView.addKeyframe(withRelativeStartTime: 0.75,relativeDuration: 0.25) { token.alpha = 0 }
    } completion: { [weak self] completed in
      guard let self, self.finish != nil else { return }
      if completed { self.complete(["count":self.count,"like":self.withLike]) }
      else { self.cancel() }
    }
    if count == 2 { effect.startAnimating() }
  }

  @objc func cancel() { complete(nil) }
  override func accessibilityPerformEscape() -> Bool { cancel(); return true }
  private func complete(_ value: PlayerMap?) {
    guard let finish else { return }
    self.finish = nil
    effect.stopAnimating()
    removeFromSuperview()
    finish(value)
  }
}
#endif
