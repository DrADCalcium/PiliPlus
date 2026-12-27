#if os(iOS)
import Flutter
import UIKit

/// iOS 15 has no UITextViewDelegate edit menu callback. Restrict the
/// extra actions to this text view's selection, including during dismissal.
private final class SuperChatText: UITextView {
  var selectAction: ((String) -> Void)?
  private var previous: [UIMenuItem]?
  private var installed = false

  override func becomeFirstResponder() -> Bool {
    guard super.becomeFirstResponder() else { return false }
    if #unavailable(iOS 16) {
      if !installed {
        installed = true
        previous = UIMenuController.shared.menuItems
        UIMenuController.shared.menuItems = (previous ?? []) + [
          UIMenuItem(title: "视频", action: #selector(openSelection)),
          UIMenuItem(title: "搜索", action: #selector(searchSelection))
        ]
      }
    }
    return true
  }
  private func restore() {
    guard installed else { return }
    UIMenuController.shared.menuItems = previous
    previous = nil
    installed = false
  }
  override func resignFirstResponder() -> Bool {
    guard super.resignFirstResponder() else { return false }
    restore()
    return true
  }
  override func willMove(toWindow newWindow: UIWindow?) {
    if newWindow == nil { restore() }
    super.willMove(toWindow: newWindow)
  }
  override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
    if action == #selector(openSelection) || action == #selector(searchSelection) {
      return installed && selectedRange.length > 0
    }
    return super.canPerformAction(action, withSender: sender)
  }
  @objc private func openSelection() { selectAction?("video") }
  @objc private func searchSelection() { selectAction?("search") }
}

/// Live overlays are driven by wall time, even when the stream is buffering.
/// Keep timers, selection and the optional image export entirely on this card.
final class PlayerSuperChat: UIControl, UITextViewDelegate {
  private let card = UIView()
  private let wallpaper = PlayerImage()
  private let face = PlayerImage()
  private let pendant = PlayerImage()
  private let nameLabel = UILabel()
  private let medal = UILabel()
  private let price = UILabel()
  private let remaining = UILabel()
  private let timestamp = UILabel()
  private let message = SuperChatText()
  private let header = UIButton(type: .custom)
  private var menuOrigin: CGPoint?
  private let close = UIButton(type: .system)
  private var ticker: Timer?
  private var paused: Int?
  private var deadline = 0
  private var exporting = false
  private let data: PlayerMap
  private let emit: (String,PlayerMap) -> Void
  let id: Int
  private var now: Int { Int(Date().timeIntervalSince1970) }

  init(id: Int, values: PlayerMap, emit: @escaping (String,PlayerMap) -> Void) {
    self.id = id
    data = values
    self.emit = emit
    deadline = values["end"] as? Int ?? 0
    super.init(frame: .zero)
    accessibilityIdentifier = "player.superChat"
    let accent = values.color("bottom", .systemBlue)
    card.layer.borderColor = accent.cgColor
    card.layer.borderWidth = 1
    card.layer.cornerRadius = 8
    card.clipsToBounds = true
    card.backgroundColor = values.color("top")
    addSubview(card)
    for image in [wallpaper,face,pendant] { image.clipsToBounds = true; card.addSubview(image) }
    wallpaper.contentMode = .scaleAspectFill
    wallpaper.show(values.string("wallpaper"), edge: 720)
    face.layer.cornerRadius = 22.5
    face.contentMode = .scaleAspectFill
    face.show(values.string("avatar"), edge: 144)
    pendant.contentMode = .scaleAspectFit
    pendant.show(values.string("frame"), edge: 166)
    for label in [nameLabel, medal, price, remaining, timestamp] {
      label.font = .systemFont(ofSize: 14)
      card.addSubview(label)
    }
    medal.text = values.string("medal")
    medal.isHidden = medal.text?.isEmpty != false
    medal.font = .systemFont(ofSize: 11, weight: .medium)
    medal.textColor = values.color("badgeText")
    medal.textAlignment = .center
    medal.backgroundColor = values.color("badge",accent)
    medal.layer.cornerRadius = 4
    medal.clipsToBounds = true
    nameLabel.text = values.string("name")
    nameLabel.textColor = values.color("nameColor", .darkGray)
    price.text = values.string("price")
    price.textColor = accent
    remaining.textColor = .gray
    remaining.textAlignment = .right
    timestamp.text = values.string("date")
    timestamp.textColor = accent
    timestamp.font = .systemFont(ofSize: 13.5)
    timestamp.textAlignment = .right
    timestamp.isHidden = true
    header.accessibilityLabel = [nameLabel.text,price.text].compactMap { $0 }.joined(separator:" ")
    header.addTarget(self, action: #selector(menuPressed), for: .touchUpInside)
    card.addSubview(header)
    message.font = .systemFont(ofSize: 14)
    message.backgroundColor = accent
    message.textColor = values.color("textColor")
    message.text = values.string("message")
    message.isEditable = false
    message.isSelectable = true
    message.textContainer.lineFragmentPadding = 0
    message.textContainerInset = UIEdgeInsets(top: 8,left: 8,bottom: 8,right: 8)
    message.delegate = self
    message.selectAction = { [weak self] phase in self?.selection(phase) }
    card.addSubview(message)
    close.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13)), for: .normal)
    close.layer.cornerRadius = 12
    close.backgroundColor = UIColor.white.withAlphaComponent(0.93)
    close.tintColor = UIColor.black.withAlphaComponent(0.54)
    close.accessibilityLabel = "关闭醒目留言"
    close.addTarget(self, action: #selector(closePressed), for: .touchUpInside)
    addSubview(close)
    alpha = min(1,max(0,values.value("opacity",1)))
  }
  required init?(coder: NSCoder) { nil }
  deinit { ticker?.invalidate() }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    ticker?.invalidate()
    ticker = nil
    if window != nil && paused == nil { start() }
  }

  private func start() {
    guard ticker == nil, !isHidden, window != nil else { return }
    remaining.text = String(max(0,deadline - now))
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      guard let self else { return }
      let seconds = self.deadline - self.now
      if seconds <= 0 { self.dismiss("expire") }
      else { self.remaining.text = String(seconds) }
    }
    ticker = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  private func dismiss(_ phase: String) {
    guard !isHidden else { return }
    isHidden = true
    ticker?.invalidate()
    ticker = nil
    emit("superChat", ["id":id,"phase":phase])
  }
  @objc private func closePressed() { dismiss("close") }

  func menuAnchor(in window: UIWindow) -> CGRect {
    let point = menuOrigin ?? convert(CGPoint(x: header.bounds.midX, y: header.bounds.midY), from: header)
    return CGRect(origin: convert(point, to: window), size: .zero)
  }

  @objc private func menuPressed(_ sender: UIButton, event: UIEvent?) {
    guard paused == nil else { return }
    menuOrigin = event?.touches(for: sender)?.first?.location(in: self)
    paused = max(0,deadline - now)
    ticker?.invalidate()
    ticker = nil
    emit("superChat", ["id":id,"phase":"menu"])
  }

  func resume(_ values: PlayerMap) {
    guard values["id"] as? Int == id, let pause = paused else { return }
    paused = nil
    menuOrigin = nil
    deadline = now + pause
    start()
  }

  private func selection(_ phase: String) {
    guard let range = message.selectedTextRange, let text = message.text(in: range), !text.isEmpty else { return }
    emit("superChat", ["id":id,"phase":phase,"text":text])
  }

  @available(iOS 16.0, *)
  func textView(_ textView: UITextView, editMenuForTextIn range: NSRange,
                suggestedActions: [UIMenuElement]) -> UIMenu? {
    let open = UIAction(title:"视频") { [weak self] _ in self?.selection("video") }
    let search = UIAction(title:"搜索") { [weak self] _ in self?.selection("search") }
    return UIMenu(children: suggestedActions + [open, search])
  }

  func place(in space: CGRect, left: CGFloat) {
    let scale = max(0.1,min(4,CGFloat(data.value("scale",1))))
    let maxWidth = max(1, (space.width - left - 37) / scale)
    let width = min(maxWidth,max(120,CGFloat(data.value("width",240))))
    let height = min(max(1,(space.height - 35) / scale), measuredHeight(width))
    bounds = CGRect(x:0,y:0,width:width + 6,height:height + 6)
    transform = CGAffineTransform(scaleX: scale,y: scale)
    center = CGPoint(x: space.minX + left + 25 + bounds.width * scale / 2,
                     y: space.maxY - 25 - bounds.height * scale / 2)
    card.frame = CGRect(x: 0,y: 6,width: width,height: height)
    close.frame = CGRect(x: width - 18,y: 0,width: 24,height: 24)
    arrange()
  }

  private func measuredHeight(_ width: CGFloat) -> CGFloat {
    61 + ceil(message.sizeThatFits(CGSize(width:width,height:.greatestFiniteMagnitude)).height)
  }

  private func arrange() {
    let w = card.bounds.width
    header.frame = CGRect(x:0,y:0,width:w,height:61)
    wallpaper.frame = header.frame
    face.frame = CGRect(x:8,y:8,width:45,height:45)
    pendant.frame = face.frame.insetBy(dx:-3.6,dy:-3.6)
    let tag: CGFloat = medal.isHidden ? 0 : min(80,ceil(medal.intrinsicContentSize.width) + 10) + 5
    medal.frame = CGRect(x:65,y:12,width:max(0,tag - 5),height:17)
    nameLabel.frame = CGRect(x:65 + tag,y:10,width:max(1,w - 73 - tag - (exporting ? 0 : 36)),height:21)
    price.frame = CGRect(x:65,y:31,width:max(1,w - 73),height:20)
    remaining.frame = CGRect(x:w - 44,y:20,width:36,height:21)
    timestamp.frame = CGRect(x:135,y:31,width:max(1,w - 143),height:20)
    message.frame = CGRect(x:0,y:61,width:w,height:max(1,card.bounds.height - 61))
  }

  /// Render a copy without the close button or transient countdown. Never
  /// sample the decoded video or export unrelated content from the screen.
  func snapshot(_ values: PlayerMap) -> FlutterStandardTypedData? {
    guard values["id"] as? Int == id, !isHidden else { return nil }
    let size = CGSize(width:400,height:measuredHeight(400))
    guard size.height <= 2048 else { return nil }
    let original = card.frame
    let offset = message.contentOffset
    let selected = message.selectedRange
    exporting = true
    remaining.isHidden = true
    timestamp.isHidden = false
    card.frame = CGRect(origin:.zero,size:size)
    message.selectedRange = NSRange(location:0,length:0)
    arrange()
    message.contentOffset = .zero
    card.layoutIfNeeded()
    defer {
      exporting = false
      remaining.isHidden = false
      timestamp.isHidden = true
      card.frame = original
      arrange()
      message.selectedRange = selected
      message.contentOffset = offset
    }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 3
    let bytes = UIGraphicsImageRenderer(size:size,format:format).pngData { context in
      card.layer.render(in:context.cgContext)
    }
    return FlutterStandardTypedData(bytes:bytes)
  }
}
#endif
