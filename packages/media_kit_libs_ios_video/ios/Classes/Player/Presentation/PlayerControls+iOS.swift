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
  let tooltip = PlayerTooltip()
  private let thinProgress = PlayerScrubber()
  private var barMotion: PlayerTransition?
  private var barGeneration = 0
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
  private let speedHint = PlayerFeedback(.speed)
  private let seekHint = PlayerFeedback(.seek)
  private let cancelHint = PlayerFeedback(.cancel)
  private let volumeHint = PlayerFeedback(.volume)
  private let brightnessHint = PlayerFeedback(.brightness)
  private let skipIndicator = PlayerSkipIndicator()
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
  private var dialog: PlayerChoiceDialog?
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
    panel?.tearDown()
    dialog?.tearDown()
    form?.tearDown()
    composer?.tearDown()
    coins?.tearDown()
    capture?.tearDown()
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
    guard window != nil, presented, navigation.buttons["clock"] != nil else { return }
    var battery: String?
    if config.flag("battery") {
      let device = UIDevice.current
      let wasMonitoring = device.isBatteryMonitoringEnabled
      if !wasMonitoring { device.isBatteryMonitoringEnabled = true }
      let level = device.batteryLevel
      if !wasMonitoring { device.isBatteryMonitoringEnabled = false }
      if level >= 0 { battery = "\(Int((level * 100).rounded()))%" }
    }
    let now = Date()
    navigation.updateClock(clockFormat.string(from: now), battery: battery)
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
    for bar in [navigation, transport, lockBar, screenshot] { bar.tooltip = tooltip }
    for (view, gradient) in [(top, topFade), (bottom, bottomFade)] {
      view.layer.addSublayer(gradient)
      let fade = UIColor(piliARGB: 0xBF000000).cgColor
      let clear = UIColor.black.withAlphaComponent(0).cgColor
      gradient.colors = view === top ? [fade,clear] : [clear,fade]
      view.isHidden = true
      addSubview(view)
    }
    top.addSubview(navigation)
    top.addSubview(social)
    bottom.addSubview(transport)
    progress.onSeek = { [weak self] phase, value in self?.seek(phase, value) }
    bottom.addSubview(progress)
    thinProgress.thin = true
    thinProgress.isHidden = true
    thinProgress.isAccessibilityElement = false
    thinProgress.accessibilityIdentifier = "player.thinProgress"
    thinProgress.onSeek = progress.onSeek
    addSubview(thinProgress)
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
    restore.layer.cornerRadius = 6
    restore.addTarget(self, action: #selector(resetZoom), for: .touchUpInside)
    addSubview(restore)
    preview.clipsToBounds = true
    preview.layer.cornerRadius = 10
    preview.isHidden = true
    addSubview(preview)
    for hint in [speedHint, seekHint, volumeHint, brightnessHint, cancelHint] { addSubview(hint) }
    addSubview(skipIndicator)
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
    tooltip.dismiss()
    gestures.cancel()
    endSkip(commit: false)
    if seeking { seek("cancel", 0) }
    social.buttons["like"]?.cancelTriple()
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
    let headerHeight: CGFloat = max(live ? 30 : 34, navigation.textHeight)
    let headerY: CGFloat = live ? 13 : 12
    // ViewSafeArea in AppBarAni only applies horizontal view padding.
    let topHeight: CGFloat = headerY * 2 + headerHeight + (extraRow ? 34 : 0)
    let bottomHeight = PlayerBarGeometry.bottomHeight(live: live, chapters: progress.hasChapters,
                                                     trend: progress.hasTrend)
    let heightsChanged = top.bounds.height != topHeight || bottom.bounds.height != bottomHeight
    if lastSize != bounds.size || lastInsets != inset {
      tooltip.dismiss()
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
    navigation.frame = CGRect(x: inset.left + headerPadding, y: headerY,
                              width: max(0, w - 2 * headerPadding), height: headerHeight)
    social.frame = CGRect(x: inset.left, y: navigation.frame.maxY, width: w, height: 34)
    transport.frame = CGRect(x: inset.left + pad, y: bottomHeight - (live ? 47 : 46),
                             width: max(0, w - 2 * pad), height: 34)
    progress.frame = CGRect(x: inset.left + 20, y: bottomHeight - 89, width: max(0, w - 40), height: 36)
    thinProgress.frame = CGRect(x: 0, y: h + 2.2 - 36, width: bounds.width, height: 36)
    if heightsChanged, let slide = barMotion {
      let now = layer.convertTime(CACurrentMediaTime(), from: nil)
      if now < slide.start + slide.duration { slideBars(from: slide.progress(at: now), now: now) }
    }
    lockBar.frame = CGRect(x: inset.left + 34, y: h / 2 - 30.6, width: 34, height: 34)
    screenshot.frame = CGRect(x: bounds.width - inset.right - 68, y: h / 2 - 30.6, width: 34, height: 34)
    let label = restore.titleLabel?.intrinsicContentSize ?? .zero
    let restoreWidth = min(bounds.width, max(56, ceil(label.width) + 30))
    let restoreHeight = max(32, ceil(label.height) + 22)
    restore.frame = CGRect(x: bounds.midX - restoreWidth / 2, y: max(0, h - 95 - restoreHeight),
                           width: restoreWidth, height: restoreHeight)
    spinner.center = CGPoint(x: bounds.midX, y: h / 2)
    loading.center = spinner.center
    retry.frame = CGRect(x: bounds.midX - 60, y: h / 2 - 20, width: 120, height: 40)
    for hint in [speedHint, seekHint, volumeHint, brightnessHint, cancelHint] {
      hint.place(in: bounds, full: config.flag("full"))
    }
    skipIndicator.place(in: bounds)
    if let image = preview.image {
      let width = previewHeight * image.size.width / max(1, image.size.height)
      preview.frame = CGRect(x: (bounds.width - width) / 2, y: (h - previewHeight) / 2,
                             width: width, height: previewHeight)
    }
    CATransaction.commit()
  }

  private func visible(_ value: Bool) {
    guard shown != value else { return }
    layoutIfNeeded()
    let now = layer.convertTime(CACurrentMediaTime(), from: nil)
    let current = barMotion?.progress(at: now) ?? (shown ? 1 : 0)
    shown = value
    navigation.setTitleMotion(value)
    if value { progress.setNeedsDisplay() }
    slideBars(from: current, now: now)
  }

  private func slideBars(from: Double, now: Double) {
    barGeneration &+= 1
    let generation = barGeneration
    let slide = PlayerTransition(from: from, to: shown ? 1 : 0, now: now,
      fullDuration: UIAccessibility.isReduceMotionEnabled || window == nil ? 0 : PlayerMotion.bars)
    barMotion = slide
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if !shown && slide.duration > 0 {
      CATransaction.setCompletionBlock { [weak self] in
        guard let self, self.barGeneration == generation, !self.shown else { return }
        self.top.isHidden = true
        self.bottom.isHidden = true
        self.top.layer.removeAnimation(forKey: "slide")
        self.bottom.layer.removeAnimation(forKey: "slide")
      }
    }
    for (bar, distance) in [(top, -top.bounds.height), (bottom, bottom.bounds.height * 1.2)] {
      bar.layer.removeAnimation(forKey: "slide")
      bar.isUserInteractionEnabled = shown
      bar.isHidden = !shown && slide.duration == 0
      guard slide.duration > 0 else { continue }
      let animation = CABasicAnimation(keyPath: "transform.translation.y")
      animation.fromValue = Double(distance) * (1 - from)
      animation.toValue = Double(distance) * (1 - slide.to)
      animation.beginTime = now
      animation.duration = slide.duration
      animation.timingFunction = .init(name: .linear)
      animation.isRemovedOnCompletion = shown
      animation.fillMode = .both
      bar.layer.add(animation, forKey: "slide")
    }
    CATransaction.commit()
  }

  func configure(_ data: PlayerMap) {
    if !data.flag("social") || !data.flag("visible") || data.flag("lock") {
      social.buttons["like"]?.cancelTriple()
    }
    if !data.flag("visible") || data.flag("lock") != config.flag("lock") { tooltip.dismiss() }
    config = data
    tooltip.font = PlayerIcons.textFont(data["top"] as? PlayerMap ?? [:], size: CGFloat(data.value("restoreFont", 14)))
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
    restore.backgroundColor = data.color("restoreBackground", UIColor.black.withAlphaComponent(0.5))
    restore.setTitleColor(data.color("restoreForeground"), for: .normal)
    restore.titleLabel?.font = .systemFont(ofSize: CGFloat(data.value("restoreFont", 14)), weight: .medium)
    updateRestore()
    updateProgressVisibility()
    setNeedsLayout()
    visible(presented)
    updateTime()
  }

  func action(_ id: String, _ phase: String) {
    if id == "like" && phase != "tap" {
      let buttons = ["like", "coin", "favorite"].compactMap { social.buttons[$0] }
      let done = buttons.count == 3 && buttons.allSatisfy { $0.selectedAction }
      for button in buttons { button.triple(phase == "hold" && !done, tint: accent) }
    }
    emit("action", ["id":id,"phase":phase])
  }

  @objc private func reload() { action("retry","tap") }
  @objc private func resetZoom() { VideoViewport.find(viewport)?.reset(animated: true); updateRestore() }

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
      thinProgress.configure(values)
      setNeedsLayout()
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
      let font = CGFloat(values.value("feedbackFont", 13))
      speedHint.display(values.string("speed"), font: font)
      let brightness = values["brightness"] as? PlayerMap
      let volume = values["volume"] as? PlayerMap
      brightnessHint.display(brightness?.string("text") ?? "", font: font, glyph: brightness)
      volumeHint.display(volume?.string("text") ?? "", font: font, glyph: volume)
      setNeedsLayout()
    case "time":
      for bar in [progress, thinProgress] {
        bar.progress(values.value("position"), total: values.value("total"), buffered: values.value("buffer"))
      }
      updateTime()
    case "emotes": composer?.receive(values)
    case "libraryUpdate": panel?.refreshLibrary(values)
    case "panelNote":
      panel?.changeNote(values)
      dialog?.changeNote(values)
    case "thumbnail": thumbnail(values)
    case "dmMenu": showMessage(values)
    case "dmClose": if !dismissMessage() { canvas.resume() }
    #if targetEnvironment(simulator)
    case "titleSample":
      layoutIfNeeded()
      return navigation.titleSample
    case "tooltipSample":
      let key = values.string("id")
      let button = navigation.buttons[key] ?? transport.buttons[key]
      button?.updateTooltip(values.flag("end") ? .ended : .began, hover: values.flag("hover"))
      return tooltip.sample
    case "playFrames": return FlutterStandardTypedData(bytes: PlayerPlayGlyph.referenceFrames())
    case "panelLayout": return panel?.layoutSample ?? dialog?.layoutSample()
    case "scheduleSample": return panel?.exerciseSchedule()
    case "tabSample": return panel?.tabSample(values)
    case "composerLayout": return composer?.layoutSample()
    case "coinPages": return coins?.pageSample()
    case "motionState":
      layoutIfNeeded()
      bottom.layoutIfNeeded()
      let button = transport.buttons["playOrPause"]
      let glyph = button?.playGlyph
      let slide = barMotion
      let center = progress.convert(CGPoint(x: 0, y: progress.trackY), to: self)
      let thin = thinProgress.convert(CGPoint(x: 0, y: thinProgress.trackY), to: self)
      let visibleHints = [speedHint, seekHint, volumeHint, brightnessHint].filter { !$0.isHidden }
      return [
        "button": button.map { ObjectIdentifier($0).hashValue } ?? 0,
        "from": glyph?.motion?.from ?? -1, "to": glyph?.motion?.to ?? -1,
        "duration": glyph?.motion?.duration ?? -1,
        "slide": slide?.duration ?? -1, "barsHidden": top.isHidden && bottom.isHidden,
        "track": [Double(center.x), Double(center.y), Double(progress.bounds.width)],
        "thinY": Double(thin.y), "attached": progress.superview === bottom && thinProgress.superview === self,
        "hints": visibleHints.count, "speedY": Double(speedHint.frame.minY),
        "speedHeight": Double(speedHint.bounds.height), "volumeHeight": Double(volumeHint.bounds.height),
        "brightnessHeight": Double(brightnessHint.bounds.height),
        "panel": panel != nil || dialog != nil
      ] as PlayerMap
    case "dismissPanel":
      panel?.cancel()
      return true
    #endif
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
              "loadingText": loading.caption, "screenshot":capture?.ready == true,"superChat":superChat?.id ?? -1,"controls":keys,"visible":shown,"progress": !live && (presented || !thinProgress.isHidden),"thin": !thinProgress.isHidden,"prompts":prompts.count,"coinAssets":coins?.artworkCount ?? 0,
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
    let source: UIView? = key == "posterMore" ? poster?.more : button
    let anchor = key == "superChat" ? superChat?.menuAnchor(in: window) :
      source.map { $0.convert($0.bounds, to: window) }
    let update: (PlayerMap) -> Void = { [weak self] data in
      var change = data
      change["request"] = panelId
      self?.emit("panelChange", change)
    }
    if let kind = PlayerChoiceDialog.Kind(rawValue: options.string("layout")), !options.flag("popup") {
      let entry = PlayerChoiceDialog(kind: kind, options: options, update: update) { [weak self] value in
        self?.dialog = nil
        result(value)
      }
      dialog = entry
      entry.present(in: window)
      return
    }
    let sheet = PlayerPanel(options: options, anchor: anchor,
      update: update, result: { [weak self] value in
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
    progress.isHidden = live
    progress.isUserInteractionEnabled = presented && !live
    thinProgress.isUserInteractionEnabled = thin && !config.flag("lock")
    if thinProgress.isHidden == thin {
      thinProgress.isHidden = !thin
      if thin { thinProgress.setNeedsDisplay() }
    }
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
    thinProgress.show(ending || corner ? nil : value)
    if ending || corner { preview.isHidden = true }
    if corner {
      cancelHint.cancelSeek(config)
    } else {
      seekHint.display(ending ? "" : PlayerTime.format(value), font: CGFloat(lastStatus.value("font", 12)),
                       duration: ending ? nil : PlayerTime.format(progress.total))
    }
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

  func skip(forward: Bool, touch: CGPoint? = nil) {
    if skipping && skipForward != forward { endSkip(commit: false) }
    skipForward = forward
    skipCount += 1
    skipTask?.cancel()
    let seconds = max(1, config["step"] as? Int ?? 10) * skipCount
    let icon = config[forward ? "fastForward" : "fastRewind"] as? PlayerMap ?? [:]
    skipIndicator.show(forward: forward, seconds: seconds, fields: icon,
                       font: CGFloat(lastStatus.value("font", 12)), touch: touch)
    setNeedsLayout()
    gestures.configure()
    let finish = DispatchWorkItem { [weak self] in self?.endSkip(commit: true) }
    skipTask = finish
    DispatchQueue.main.asyncAfter(deadline: .now() + PlayerMotion.skipSubmit, execute: finish)
  }

  func extendSkip(_ point: CGPoint) -> Bool {
    guard skipIndicator.frame.contains(point) else { return false }
    skip(forward: skipForward, touch: point)
    return true
  }

  private func endSkip(commit: Bool) {
    guard skipping else { return }
    skipTask?.cancel()
    skipTask = nil
    let seconds = max(1, config["step"] as? Int ?? 10) * skipCount
    skipCount = 0
    skipIndicator.isHidden = true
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
