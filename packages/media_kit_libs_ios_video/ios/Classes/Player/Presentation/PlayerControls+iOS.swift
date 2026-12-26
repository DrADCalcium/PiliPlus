#if os(iOS)
import CoreVideo
import Flutter
import UIKit

/// This view is a sibling of the untransformed captions and message layers.
/// Only the video content is zoomed, cropped or rotated.
final class PlayerControls: UIView {
  let canvas: OverlayCanvas
  let viewport: Int
  let progress = PlayerScrubber()
  let emit: (String, PlayerMap) -> Void
  private(set) var config = PlayerMap()
  private var gestures: PlayerGestures!
  var rules: PlayerGesture { PlayerGesture(size: bounds.size, config: config) }
  private let top = UIView()
  private let bottom = UIView()
  private let topFade = CAGradientLayer()
  private let bottomFade = CAGradientLayer()
  private let navigation = PlayerBar()
  private let social = PlayerBar()
  private let transport = PlayerBar()
  private let lockBar = PlayerBar()
  private let screenshot = PlayerBar()
  private var superChat: PlayerSuperChat?
  private let reconnect = UIView()
  private let spinner = UIActivityIndicatorView(style: .medium)
  private let loading = PlayerLoading()
  private var poster: PlayerPoster?
  private var clock: Timer?
  private let clockFormat: DateFormatter = {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.dateFormat = "HH:mm"
    return format
  }()
  private let topToast = UILabel()
  private let meter = UILabel()
  private let skipLabel = UILabel()
  private let skipFade = CAGradientLayer()
  private let restore = UIButton(type: .system)
  private lazy var prompts = PlayerPrompts(emit: emit)
  private let preview = UIImageView()
  private let retry = UIButton(type: .system)
  private var message: UIView?
  private var skipTask: DispatchWorkItem?
  private var skipCount = 0
  private var skipForward = true
  private(set) var corner = false
  private var seeking = false
  private var previousSecond = -1
  private var shown = false
  private var lastSize = CGSize.zero
  private var lastInsets = UIEdgeInsets.zero
  private var progressConfig = PlayerMap()
  private var lastStatus = PlayerMap()
  private var previewPage = -1
  private var previewSource: CGImage?
  private var previewHeight: CGFloat = 81
  private var listeners = [NSObjectProtocol]()
  private(set) var panel: PlayerPanel?
  private var form: PlayerForm?
  private var composer: PlayerComposer?
  private var coins: PlayerCoins?
  private var capture: PlayerScreenshot?

  func showScreenshot(_ pixel: CVPixelBuffer, border: UIColor, result: @escaping FlutterResult) {
    guard let window, capture == nil else { return result(nil) }
    closePanels()
    interrupt()
    let preview = PlayerScreenshot(border: border) { [weak self] value in
      self?.capture = nil
      result(value)
    }
    capture = preview
    preview.present(pixel, in: window)
  }

  func showCoins(_ data: PlayerMap, result: @escaping FlutterResult) {
    guard let window else { return result(nil) }
    closePanels()
    interrupt()
    let overlay = PlayerCoins(data, update: emit) { [weak self] value in
      self?.coins = nil
      result(value)
    }
    coins = overlay
    overlay.present(in: window)
  }

  func compose(_ data: PlayerMap, result: @escaping FlutterResult) {
    guard let window else { return result(nil) }
    closePanels()
    interrupt()
    let entry = PlayerComposer(options: data, update: emit) { [weak self] value in
      self?.composer = nil
      result(value)
    }
    composer = entry
    entry.present(in: window)
  }

  func closePanels() {
    panel?.cancel()
    form?.cancel()
    composer?.cancel()
    coins?.cancel()
    capture?.cancel()
  }

  func showForm(_ options: PlayerMap, result: @escaping FlutterResult) {
    guard let window else { return result(nil) }
    closePanels()
    interrupt()
    let entry = PlayerForm(options: options) { [weak self] value in
      self?.form = nil
      result(value)
    }
    form = entry
    entry.present(in: window)
  }
  var skipping: Bool { skipCount > 0 }
  private var live: Bool { config.flag("live") }
  var presented: Bool { config.flag("visible") && !config.flag("lock") }
  private var accent: UIColor { progressConfig.color("accent") }
  private var extraRow: Bool { config.flag("social") }
  private func refreshClock() {
    clock?.invalidate()
    clock = nil
    guard window != nil, presented, let button = navigation.buttons["clock"] else { return }
    var prefix = ""
    if config.flag("battery") {
      let device = UIDevice.current
      let wasMonitoring = device.isBatteryMonitoringEnabled
      if !wasMonitoring { device.isBatteryMonitoringEnabled = true }
      let level = device.batteryLevel
      if !wasMonitoring { device.isBatteryMonitoringEnabled = false }
      if level >= 0 { prefix = "\(Int((level * 100).rounded()))%   " }
    }
    let now = Date()
    button.caption.text = prefix + clockFormat.string(from: now)
    button.accessibilityLabel = button.caption.text
    let delay = 60.05 - now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
    clock = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
      self?.refreshClock()
    }
  }

  init(canvas: OverlayCanvas, viewport: Int, emit: @escaping (String, PlayerMap) -> Void) {
    self.canvas = canvas
    self.viewport = viewport
    self.emit = emit
    super.init(frame: .zero)
    backgroundColor = .clear
    clipsToBounds = true
    for (view, gradient) in [(top, topFade), (bottom, bottomFade)] {
      view.layer.addSublayer(gradient)
      let fade = UIColor.black.withAlphaComponent(0.75).cgColor
      let clear = UIColor.black.withAlphaComponent(0).cgColor
      gradient.colors = view === top ? [fade,clear] : [clear,fade]
      view.isHidden = true
      addSubview(view)
    }
    top.addSubview(navigation)
    top.addSubview(social)
    bottom.addSubview(transport)
    progress.onSeek = { [weak self] phase, value in self?.seek(phase, value) }
    addSubview(progress)
    for view in [lockBar, screenshot] {
      view.backgroundColor = UIColor(piliARGB: 0x45000000)
      view.layer.cornerRadius = 8
      addSubview(view)
    }
    restore.isHidden = true
    restore.setTitle("还原屏幕", for: .normal)
    restore.setTitleColor(.white, for: .normal)
    restore.titleLabel?.font = .systemFont(ofSize: 13)
    restore.backgroundColor = UIColor.black.withAlphaComponent(0.50)
    restore.layer.cornerRadius = 14
    restore.addTarget(self, action: #selector(resetZoom), for: .touchUpInside)
    addSubview(restore)
    preview.clipsToBounds = true
    preview.layer.cornerRadius = 10
    preview.isHidden = true
    addSubview(preview)
    skipLabel.layer.addSublayer(skipFade)
    skipLabel.numberOfLines = 2
    for label in [meter, topToast, skipLabel] {
      label.font = .systemFont(ofSize: 12)
      label.textColor = .white
      label.textAlignment = .center
      label.isHidden = true
      if label !== skipLabel {
        label.backgroundColor = UIColor(piliARGB: 0x88000000)
        label.layer.cornerRadius = 16
        label.clipsToBounds = true
      }
      addSubview(label)
    }
    spinner.color = .white
    spinner.hidesWhenStopped = true
    reconnect.isHidden = true
    reconnect.isUserInteractionEnabled = false
    reconnect.backgroundColor = .black.withAlphaComponent(0.26)
    addSubview(reconnect)
    addSubview(spinner)
    loading.addTarget(self, action: #selector(reload), for: .touchUpInside)
    addSubview(loading)
    retry.setTitle("点击重试", for: .normal)
    retry.titleLabel?.font = .systemFont(ofSize: 14)
    retry.setTitleColor(.white, for: .normal)
    retry.addTarget(self, action: #selector(reload), for: .touchUpInside)
    retry.isHidden = true
    addSubview(retry)
    addSubview(prompts)
    gestures = PlayerGestures(self)
    for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
      listeners.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        self?.interrupt()
      })
    }
  }
  required init?(coder: NSCoder) { nil }

  deinit {
    for listener in listeners { NotificationCenter.default.removeObserver(listener) }
    skipTask?.cancel()
    clock?.invalidate()
  }

  func interrupt() {
    gestures.cancel()
    endSkip(commit: false)
    if seeking { seek("cancel", 0) }
    for button in social.buttons.values { button.triple(false, tint: accent) }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil { interrupt(); closePanels() }
    refreshClock()
  }

  private var area: UIEdgeInsets {
    if config.flag("removeSafeArea") { return .zero }
    // Flutter may already have inset the player on its page.
    var insets = safeAreaInsets
    if !config.flag("full") { insets.left = 0; insets.right = 0 }
    return insets
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if let poster {
      poster.frame = bounds
      return
    }
    let inset = area
    let w = max(0, bounds.width - inset.left - inset.right)
    let h = bounds.height
    prompts.frame = bounds
    reconnect.frame = bounds
    superChat?.place(in: bounds, left: inset.left)
    prompts.setControls(visible: presented, locked: config.flag("lock"), full: config.flag("full"), insets: inset)
    let pad: CGFloat = live ? 14 : 10
    let headerPadding: CGFloat = live ? 14 : 0
    let headerHeight: CGFloat = live && !config.flag("full") ? 30 : 34
    let headerY: CGFloat = live ? 13 : 12
    let topHeight: CGFloat = headerY * 2 + headerHeight + inset.top + (extraRow ? 34 : 0)
    let bottomHeight: CGFloat = (live ? 60 : 79) + inset.bottom
    if lastSize != bounds.size || lastInsets != inset {
      lastSize = bounds.size
      lastInsets = inset
      _ = dismissMessage()
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    top.frame = CGRect(x: 0, y: -1, width: bounds.width, height: topHeight)
    bottom.frame = CGRect(x: 0, y: h + 1 - bottomHeight, width: bounds.width, height: bottomHeight)
    topFade.frame = top.bounds
    bottomFade.frame = bottom.bounds
    navigation.frame = CGRect(x: inset.left + headerPadding, y: inset.top + headerY,
                              width: max(0, w - 2 * headerPadding), height: headerHeight)
    social.frame = CGRect(x: inset.left, y: navigation.frame.maxY, width: w, height: 34)
    transport.frame = CGRect(x: inset.left + pad, y: bottomHeight - inset.bottom - (live ? 47 : 46),
                             width: max(0, w - 2 * pad), height: 34)
    progress.frame = progress.thin ? CGRect(x: 0, y: h - 36, width: bounds.width, height: 36) :
      CGRect(x: inset.left + 20, y: h - inset.bottom - 88, width: max(0, w - 40), height: 36)
    lockBar.frame = CGRect(x: inset.left + 34, y: h / 2 - 30.6, width: 34, height: 34)
    screenshot.frame = CGRect(x: bounds.width - inset.right - 68, y: h / 2 - 30.6, width: 34, height: 34)
    restore.frame = CGRect(x: bounds.midX - 45, y: max(0, h - inset.bottom - 118), width: 90, height: 30)
    spinner.center = CGPoint(x: bounds.midX, y: h / 2)
    loading.center = spinner.center
    retry.frame = CGRect(x: bounds.midX - 60, y: h / 2 - 20, width: 120, height: 40)
    centerToast(meter, y: h / 2)
    centerToast(topToast, y: config.flag("full") ? 55 : 42)
    skipLabel.frame = CGRect(x: skipForward ? bounds.width * 0.75 : 0, y: 0, width: bounds.width / 4, height: h)
    skipFade.frame = skipLabel.bounds
    if let image = preview.image {
      let width = previewHeight * image.size.width / max(1, image.size.height)
      preview.frame = CGRect(x: (bounds.width - width) / 2, y: (h - previewHeight) / 2,
                             width: width, height: previewHeight)
    }
    CATransaction.commit()
  }

  private func centerToast(_ label: UILabel, y: CGFloat) {
    let w = min(bounds.width, max(52, ceil(label.intrinsicContentSize.width) + 20))
    label.frame = CGRect(x: bounds.midX - w / 2, y: y - 16, width: w, height: 32)
  }

  private func visible(_ value: Bool) {
    guard shown != value else { return }
    shown = value
    navigation.setTitleMotion(value)
    layoutIfNeeded()
    for (bar, translation) in [(top,-top.bounds.height),(bottom,bottom.bounds.height * 1.2)] {
      bar.isHidden = false
      bar.isUserInteractionEnabled = value
      let slide = CABasicAnimation(keyPath: "transform.translation.y")
      slide.fromValue = value ? translation : 0
      slide.toValue = value ? 0 : translation
      slide.duration = 0.1
      slide.timingFunction = .init(name: .linear)
      bar.layer.add(slide, forKey: "slide")
    }
    if !value {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
        guard let self, !self.shown else { return }
        self.top.isHidden = true
        self.bottom.isHidden = true
      }
    }
  }

  func configure(_ data: PlayerMap) {
    config = data
    let run: (String,String) -> Void = { [weak self] in self?.action($0, $1) }
    navigation.configure(data["top"] as? PlayerMap ?? [:], action: run)
    social.configure(data["extra"] as? PlayerMap ?? [:], action: run)
    social.isHidden = !extraRow
    transport.configure(data["bottom"] as? PlayerMap ?? [:], action: run)
    lockBar.configure(data["left"] as? PlayerMap ?? [:], action: run)
    screenshot.configure(data["right"] as? PlayerMap ?? [:], action: run)
    refreshClock()
    lockBar.isHidden = !data.flag("visible") || lockBar.buttons.isEmpty
    screenshot.isHidden = !presented || screenshot.buttons.isEmpty
    gestures.configure()
    updateRestore()
    updateProgressVisibility()
    setNeedsLayout()
    visible(presented)
    updateTime()
  }

  func action(_ id: String, _ phase: String) {
    if id == "like" && phase != "tap" {
      for button in social.buttons.values where ["like","coin","favorite"].contains(button.id) {
        button.triple(phase == "hold", tint: accent)
      }
    }
    emit("action", ["id":id,"phase":phase])
  }

  @objc private func reload() { action("retry","tap") }
  @objc private func resetZoom() { VideoViewport.find(viewport)?.reset(); updateRestore() }

  func updateRestore() {
    restore.isHidden = !presented || VideoViewport.find(viewport)?.adjusted != true
  }

  func update(_ method: String, _ values: PlayerMap) -> Any? {
    switch method {
    case "poster":
      guard poster == nil else { return true }
      let view = PlayerPoster(values) { [weak self] id, phase in self?.action(id, phase) }
      poster = view
      addSubview(view)
      view.frame = bounds
    case "posterCover": poster?.show(values)
    case "posterIcon": poster?.icon(values)
    case "controls": configure(values)
    case "superChat":
      superChat?.removeFromSuperview()
      superChat = nil
      if let id = values["id"] as? Int {
        let card = PlayerSuperChat(id: id, values: values, emit: emit)
        superChat = card
        addSubview(card)
        setNeedsLayout()
      }
    case "superChatImage": return superChat?.snapshot(values)
    case "superChatResume": superChat?.resume(values)
    case "prompts": prompts.show(values)
    case "markers":
      progressConfig = values
      progress.configure(values)
    case "status":
      lastStatus = values
      reconnect.isHidden = !values.flag("reconnecting")
      if !reconnect.isHidden { spinner.startAnimating() } else { spinner.stopAnimating() }
      loading.show(values.flag("buffering") && reconnect.isHidden,
                   seconds: values["buffered"] as? Int, font: CGFloat(values.value("font", 12)))
      retry.isHidden = !values.flag("retry")
      if !retry.isHidden && !values.string("error").isEmpty {
        retry.setTitle(values.string("error"), for: .normal)
      }
      if !seeking {
        topToast.text = values.string("speed")
        topToast.isHidden = topToast.text?.isEmpty != false
      }
      let text = values.string("meter")
      if !text.isEmpty {
        meter.layer.removeAllAnimations()
        meter.text = text
        meter.alpha = 1
        meter.isHidden = false
      } else if !meter.isHidden && meter.alpha > 0 {
        UIView.animate(withDuration: 0.15, animations: { self.meter.alpha = 0 }) { [weak self] _ in
          if self?.meter.alpha == 0 { self?.meter.isHidden = true }
        }
      }
      setNeedsLayout()
    case "time":
      progress.progress(values.value("position"), total: values.value("total"), buffered: values.value("buffer"))
      updateTime()
    case "emotes": composer?.receive(values)
    case "libraryUpdate": panel?.refreshLibrary(values)
    case "panelNote": panel?.changeNote(values)
    case "thumbnail": thumbnail(values)
    case "dmMenu": showMessage(values)
    case "dmClose": if !dismissMessage() { canvas.resume() }
    case "diagnostics":
      layoutIfNeeded()
      var frames = [String:[Double]]()
      for bar in [navigation, transport] {
        bar.layoutIfNeeded()
        for (key, button) in bar.buttons {
          let frame = button.convert(button.bounds, to: self)
          frames[key] = [Double(frame.minX), Double(frame.minY), Double(frame.width), Double(frame.height)]
        }
      }
      let keys = navigation.buttons.keys.sorted() + transport.buttons.keys.sorted()
      return ["frames": frames, "restore": !restore.isHidden, "poster": poster?.ready == true, "loading": !loading.isHidden, "loadingFrames": loading.frameCount,
              "loadingText": loading.caption, "screenshot":capture?.ready == true,"superChat":superChat?.id ?? -1,"controls":keys,"visible":shown,"progress": !progress.isHidden,"thin": progress.thin,"prompts":prompts.count,"coinAssets":coins?.artworkCount ?? 0,
              "icons":(Array(navigation.buttons.values) + Array(transport.buttons.values)).filter { $0.loadedIcon }.count]
    default: return nil
    }
    return true
  }

  func showPanel(_ options: PlayerMap, result: @escaping FlutterResult) {
    guard let window else { return result(nil) }
    closePanels()
    interrupt()
    let key = options.string("anchor")
    let button = transport.buttons[key] ?? navigation.buttons[key] ?? social.buttons[key]
    let panelId = options["request"] as? Int ?? -1
    let anchor: UIView? = key == "posterMore" ? poster?.more : key == "superChat" ? superChat : button
    let sheet = PlayerPanel(options: options, anchor: anchor.map { $0.convert($0.bounds, to: window) },
      update: { [weak self] data in
        var change = data
        change["request"] = panelId
        self?.emit("panelChange", change)
      }, result: { [weak self] value in
        self?.panel = nil
        result(value)
      })
    panel = sheet
    sheet.present(in: window)
  }

  private func updateTime() {
    if let label = transport.buttons["time"]?.caption {
      PlayerTime.label(label, position: progress.current, total: progress.total, size: config.value("timeSize",10))
    }
  }

  private func updateProgressVisibility() {
    let thin = PlayerBarGeometry.thinBar(config.string("thin"), full: config.flag("full"),
                                        controls: config.flag("visible"), seeking: seeking, live: live)
    progress.thin = thin
    progress.isHidden = live || (!presented && !thin)
    progress.isUserInteractionEnabled = presented && !live
    progress.setNeedsDisplay()
    setNeedsLayout()
  }

  func seek(_ phase: String, _ value: Double) {
    guard !live, !config.flag("lock") || phase == "cancel" else { return }
    if phase == "cancel" && !seeking { return }
    if phase == "corner" && corner { return }
    let ending = phase == "cancel" || phase == "commit"
    let previousCorner = corner
    corner = phase == "corner"
    seeking = !ending
    progress.show(ending || corner ? nil : value)
    if ending || corner { preview.isHidden = true }
    topToast.text = ending ? lastStatus.string("speed") : corner ? "松开手指，取消进退" :
      PlayerTime.format(value) + " / " + PlayerTime.format(progress.total)
    topToast.isHidden = topToast.text?.isEmpty != false
    updateTime()
    updateProgressVisibility()
    let second = Int(value / 1000)
    if phase != "move" || previousSecond != second || previousCorner {
      previousSecond = second
      emit("seek", ["phase":phase,"ms":Int(value.rounded())])
    }
  }

  private func thumbnail(_ data: PlayerMap) {
    guard seeking && !corner && previousSecond == (data["second"] as? Int) else { return }
    let page = data["page"] as? Int ?? -1
    if let raw = data["image"] as? FlutterStandardTypedData {
      previewSource = UIImage(data: raw.data)?.cgImage
      previewPage = page
    }
    guard page == previewPage, let source = previewSource else { return }
    let cols = max(1, data["cols"] as? Int ?? 1)
    let rows = max(1, data["rows"] as? Int ?? 1)
    let w = source.width / cols, h = source.height / rows
    let area = CGRect(x: (data["x"] as? Int ?? 0) * w, y: (data["y"] as? Int ?? 0) * h,
                      width: w, height: h)
    guard let crop = source.cropping(to: area) else { return }
    previewHeight = CGFloat(data.value("height",81))
    preview.image = UIImage(cgImage: crop)
    preview.isHidden = false
    setNeedsLayout()
  }

  func skip(forward: Bool) {
    if skipping && skipForward != forward { endSkip(commit: false) }
    skipForward = forward
    skipCount += 1
    skipTask?.cancel()
    let seconds = max(1, config["step"] as? Int ?? 10) * skipCount
    skipLabel.text = forward ? "▶▶\n快进\(seconds)秒" : "◀◀\n快退\(seconds)秒"
    skipLabel.isHidden = false
    skipFade.colors = [UIColor.clear.cgColor, UIColor(piliARGB: 0x88767676).cgColor]
    skipFade.startPoint = CGPoint(x: forward ? 0 : 1, y: 0.5)
    skipFade.endPoint = CGPoint(x: forward ? 1 : 0, y: 0.5)
    setNeedsLayout()
    gestures.configure()
    let finish = DispatchWorkItem { [weak self] in self?.endSkip(commit: true) }
    skipTask = finish
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: finish)
  }

  func extendSkip(_ point: CGPoint) -> Bool {
    guard skipLabel.frame.contains(point) else { return false }
    skip(forward: skipForward)
    return true
  }

  private func endSkip(commit: Bool) {
    guard skipping else { return }
    skipTask?.cancel()
    skipTask = nil
    let seconds = max(1, config["step"] as? Int ?? 10) * skipCount
    skipCount = 0
    skipLabel.isHidden = true
    gestures.configure()
    if commit { emit("skip", ["seconds":skipForward ? seconds : -seconds]) }
  }

  @discardableResult
  func dismissMessage() -> Bool {
    guard let message else { return false }
    self.message = nil
    message.removeFromSuperview()
    canvas.resume()
    return true
  }

  private func showMessage(_ values: PlayerMap) {
    guard let entries = values["buttons"] as? [PlayerMap], !entries.isEmpty else {
      canvas.resume(); return
    }
    let rect = CGRect(x: values.value("x"), y: values.value("y"),
                      width: values.value("w"), height: values.value("h"))
    let point = CGPoint(x: values.value("tapX"), y: values.value("tapY"))
    let spec = PlayerGesture.bubble(point: point, item: rect, width: bounds.width,
                                    height: bounds.height, count: entries.count)
    let menu = UIView(frame: spec.frame)
    let box = CGRect(x: 0, y: spec.above ? 0 : 5, width: spec.frame.width, height: 30)
    let path = UIBezierPath(roundedRect: box, cornerRadius: 6)
    let y = spec.above ? box.maxY : box.minY
    path.move(to: CGPoint(x: spec.arrowX - 5, y: y))
    path.addLine(to: CGPoint(x: spec.arrowX, y: y + (spec.above ? 5 : -5)))
    path.addLine(to: CGPoint(x: spec.arrowX + 5, y: y))
    path.close()
    let shape = CAShapeLayer()
    shape.path = path.cgPath
    shape.fillColor = UIColor.black.withAlphaComponent(0.8).cgColor
    menu.layer.addSublayer(shape)
    let w = box.width / CGFloat(entries.count)
    for (index, entry) in entries.enumerated() {
      let button = PlayerButton(entry) { [weak self] id, _ in
        self?.emit("dmAction", ["action":id,"id":values["id"] as? Int ?? 0])
        self?.dismissMessage()
      }
      button.frame = CGRect(x: CGFloat(index) * w, y: box.minY, width: w, height: box.height)
      menu.addSubview(button)
    }
    message?.removeFromSuperview()
    message = menu
    addSubview(menu)
  }
}
#endif
