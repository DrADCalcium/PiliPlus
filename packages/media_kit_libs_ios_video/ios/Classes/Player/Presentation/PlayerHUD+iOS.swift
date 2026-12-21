#if os(iOS)
import AVFoundation
import Flutter
import UIKit

final class PlayerHUDRoot: UIView {
  let overlay = OverlayCanvas()
  var controls: PlayerControls? {
    didSet {
      oldValue?.removeFromSuperview()
      if let controls { addSubview(controls); setNeedsLayout() }
    }
  }
  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    clipsToBounds = true
    addSubview(overlay)
  }
  required init?(coder: NSCoder) { nil }
  override func layoutSubviews() {
    super.layoutSubviews()
    overlay.frame = bounds
    controls?.frame = bounds
  }
}

final class PlayerHUDFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  private let capture: (Int) -> CVPixelBuffer?

  init(_ registrar: FlutterPluginRegistrar, capture: @escaping (Int) -> CVPixelBuffer?) {
    self.capture = capture
    messenger = registrar.messenger()
    super.init()
    registrar.register(self, withId: "piliplus/player-hud")
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?)
    -> FlutterPlatformView {
    PlayerHUD(frame: frame, id: viewId, args: args as? [String: Any] ?? [:],
              messenger: messenger, capture: capture)
  }
}

/// A view-scoped channel prevents late actions from an outgoing full-screen
/// host being delivered to a new one. Positive engine keys denote AVPlayer,
/// negative keys denote Swift mpv. Neither is a native pointer.
final class PlayerHUD: NSObject, FlutterPlatformView {
  private static let registry = NSMapTable<NSNumber, PlayerHUD>.strongToWeakObjects()
  private let key: NSNumber
  let root = PlayerHUDRoot(frame: .zero)
  var canvas: OverlayCanvas { root.overlay }
  let channel: FlutterMethodChannel
  let viewport: Int
  private var mpv = [String: String]()
  private var source = 0

  static func active(_ engine: Int) -> PlayerHUD? {
    registry.object(forKey: NSNumber(value: engine))
  }

  init(frame: CGRect, id: Int64, args: [String: Any], messenger: FlutterBinaryMessenger,
       capture: @escaping (Int) -> CVPixelBuffer?) {
    key = NSNumber(value: args["engine"] as? Int ?? 0)
    viewport = args["viewport"] as? Int ?? 0
    channel = FlutterMethodChannel(name: "piliplus/player-hud/\(id)", binaryMessenger: messenger)
    super.init()
    root.frame = frame
    root.backgroundColor = .clear
    root.clipsToBounds = true
    canvas.live = args["live"] as? Bool == true
    canvas.frame = root.bounds
    canvas.captions.onPadding = { [weak self] value in self?.send("padding", ["bottom": value]) }
    canvas.captions.onFrame = { [weak self] rect in
      guard let rect else { self?.send("captionFrame"); return }
      self?.send("captionFrame", ["left": rect.minX, "top": rect.minY,
                                  "width": rect.width, "height": rect.height])
    }
    if args["controls"] as? Bool == true {
      root.controls = PlayerControls(canvas: canvas, viewport: viewport) { [weak self] action, data in
        self?.send(action, data)
      }
      canvas.onCloseMenu = { [weak self] in _ = self?.root.controls?.dismissMessage() }
    }
    Self.registry.setObject(self, forKey: key)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, Self.registry.object(forKey: self.key) === self else { return result(nil) }
      let data = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "screenshot":
        let id = self.key.int64Value
        guard let controls = self.root.controls else { return result(nil) }
        let pixel = id < 0 ? PiliNativeFrames.generation(for: id).flatMap {
          PiliNativeFrames.buffer(for: id, generation: $0)
        } : capture(Int(id))
        guard let frame = pixel else { return result(nil) }
        controls.showScreenshot(frame, border: data.color("border"), result: result)
      case "coins":
        guard let controls = self.root.controls else { return result(nil) }
        controls.showCoins(data, result: result)
      case "compose":
        guard let controls = self.root.controls else { return result(nil) }
        controls.compose(data, result: result)
      case "form":
        guard let controls = self.root.controls else { return result(nil) }
        controls.showForm(data, result: result)
      case "panel":
        guard let controls = self.root.controls else { return result(nil) }
        controls.showPanel(data, result: result)
      case "closePanel":
        self.root.controls?.closePanels()
        result(true)
      case "sync":
        if let media = data["media"] as? Double, let speed = data["rate"] as? Double {
          if self.key.intValue < 0 {
            self.mpv["playing"] = speed > 0 ? "yes" : "no"
            self.mpv["speed"] = String(speed > 0 ? speed : 1)
            self.mpv["time-pos"] = String(media)
          }
          self.canvas.engine(media: media, speed: speed)
        }
        result(true)
      case "captionBegin":
        let point = CGPoint(x: data["x"] as? Double ?? 0, y: data["y"] as? Double ?? 0)
        result(self.canvas.captions.beginDrag(point))
      case "captionMove":
        self.canvas.captions.drag(CGFloat(data["dy"] as? Double ?? 0))
        result(true)
      case "captionEnd":
        self.canvas.captions.endDrag(cancelled: data["cancel"] as? Bool == true)
        result(true)
      default:
        result(self.root.controls?.update(call.method, data) ?? self.canvas.command(call.method, data))
      }
    }
  }

  func view() -> UIView { root }

  deinit {
    root.controls?.closePanels()
    channel.setMethodCallHandler(nil)
    if Self.registry.object(forKey: key) === self { Self.registry.removeObject(forKey: key) }
  }

  func send(_ name: String, _ args: [String: Any] = [:]) {
    guard Self.registry.object(forKey: key) === self else { return }
    channel.invokeMethod(name, arguments: args)
  }

  func observe(_ player: AVPlayer) {
    let time = player.currentTime().seconds
    guard time.isFinite && time >= 0 else { return }
    canvas.engine(media: time, speed: player.timeControlStatus == .playing ? Double(player.rate) : 0)
  }

  func observeMpv(_ event: [String: Any]) {
    guard let delta = event["properties"] as? [String: String],
          let next = event["source"] as? Int, next >= source else { return }
    if next > source {
      if source != 0 { mpv.removeAll() }
      source = next
      canvas.captions.embedded = ""
    }
    for name in ["time-pos", "playing", "speed", "seeking", "paused-for-cache", "sub-text", "secondary-sub-text"] {
      if let value = delta[name] { mpv[name] = value }
    }
    if delta["sub-text"] != nil || delta["secondary-sub-text"] != nil {
      canvas.captions.embedded = [mpv["sub-text"], mpv["secondary-sub-text"]]
        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
      _ = canvas.captions.update(at: canvas.mediaTime)
    }
    let playing = mpv["playing"] == "yes" && mpv["paused-for-cache"] != "yes" && mpv["seeking"] != "yes"
    guard let media = Double(mpv["time-pos"] ?? "") else { return }
    canvas.engine(media: media, speed: playing ? (Double(mpv["speed"] ?? "") ?? 1) : 0,
                  seek: event["seek"] as? Int)
  }
}
#endif
