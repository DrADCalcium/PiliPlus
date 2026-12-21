#if os(iOS)
import Flutter
import UIKit

/// The messenger holds only positive session ids. The old surface protocol
/// uses negative ids for Swift-owned sessions and resolves them on main.
/// No native pointer is ever sent to Dart for these sessions.
final class NativeMpvPlugin: NSObject, FlutterPlatformViewFactory {
  private final class Session {
    let wire: PlayerWire
    var engine: MpvPlayback?
    var display: SdrDisplay?
    var overlay = MpvOverlayState()
    init(_ wire: PlayerWire) { self.wire = wire }
  }

  private let queue: DispatchQueue
  private let channel: FlutterMethodChannel
  private let invalidate: (Int) -> [MpvHostView]
  private var sessions = [Int: Session]()

  init(registrar: FlutterPluginRegistrar, queue: DispatchQueue,
       invalidate: @escaping (Int) -> [MpvHostView]) {
    self.queue = queue
    self.invalidate = invalidate
    channel = FlutterMethodChannel(name: "piliplus/native-mpv", binaryMessenger: registrar.messenger())
    super.init()
    registrar.register(self, withId: "piliplus/native-mpv-view")
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      self.handle(call, result: result)
    }
  }

  deinit {
    for session in sessions.values {
      session.display?.close()
      if let engine = session.engine { queue.async { engine.close() } }
    }
  }

  func restoreOverlay(_ hud: PlayerHUD, key: Int) {
    guard key < 0, key != .min, let session = sessions[-key] else { return }
    hud.observeMpv(session.overlay)
  }

  func resolve(_ key: Int) -> Int? {
    guard key < 0, key != .min, let engine = sessions[-key]?.engine else { return nil }
    return Int(bitPattern: engine.handle)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?)
    -> FlutterPlatformView {
    let key = ((args as? [String: Any])?["session"] as? Int) ?? 0
    return SdrPlatformView(frame: frame, display: sessions[key]?.display, arguments: args)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "negotiate" {
      return result(["protocolVersion":PlayerWire.version, "capabilities":["mpv","sdr","edr"]])
    }
    guard call.method == "dispatch", let args = call.arguments as? [String: Any],
          let command = PlayerWire.Command(args) else { return result(nil) }
    let id = command.handle
    if command.method == "open" {
      guard sessions[id] == nil, let wire = PlayerWire(command),
            let options = command.arguments["options"] as? [String: String],
            let vo = options["vo"], ["gpu-next", "libmpv", "null"].contains(vo)
      else { return result(nil) }
      let session = Session(wire)
      sessions[id] = session
      let display = vo == "libmpv" ? SdrDisplay(key: -Int64(id)) : nil
      session.display = display
      let publish: ([String: Any]) -> Void = { [weak self, weak session] update in
        DispatchQueue.main.async {
          guard let self, let session, self.sessions[id] === session else { return }
          if session.overlay.merge(update) {
            PlayerHUD.active(-id)?.observeMpv(session.overlay)
          }
          var raw = update
          raw["session"] = id
          if let event = session.wire.event(raw) {
            self.channel.invokeMethod("event", arguments: event)
          }
        }
      }
      let queue = self.queue
      queue.async { [weak self] in
        do {
          let engine = try MpvPlayback(queue: queue, options: options, emit: publish)
          do {
            if let display {
              engine.sink = try SdrRenderer(handle: engine.handle, display: display, event: publish)
              try engine.set("vid", "auto")
            }
          } catch {
            engine.close()
            throw error
          }
          let initial = engine.snapshot()
          DispatchQueue.main.async { [weak self] in
            guard let self, self.sessions[id] === session else {
              queue.async { engine.close() }
              return result(command.reply(nil))
            }
            session.engine = engine
            result(command.reply(initial))
          }
        } catch {
          DispatchQueue.main.async { [weak self] in
            if self?.sessions[id] === session { self?.sessions[id] = nil }
            display?.close()
            result(FlutterError(code: "mpv-init", message: "Native player unavailable",
                                details: (error as? MpvFailure).map { String(describing: $0) }))
          }
        }
      }
      return
    }
    guard let session = sessions[id] else {
      return result(command.method == "release" ? command.reply(true) : nil)
    }
    guard session.wire.accept(command) else { return result(nil) }
    if command.method == "release" {
      sessions[id] = nil
      session.display?.close()
      let engine = session.engine
      let hosts = engine.map { invalidate(Int(bitPattern: $0.handle)) } ?? []
      queue.async {
        engine?.close()
        DispatchQueue.main.async {
          // Keep unretained CAMetalLayer pointers alive through destruction.
          withExtendedLifetime(hosts) { result(command.reply(true)) }
        }
      }
      return
    }
    guard let engine = session.engine else { return result(nil) }
    if command.method == "screenshot", let display = session.display {
      // Pin the submitted frame, not a mutable decoder pointer. PNG encoding
      // must never block presentation, libmpv's event queue, or playback.
      guard let frame = display.currentFrame() else { return result(command.reply(nil)) }
      DispatchQueue.global(qos: .userInitiated).async { [weak self, weak session] in
        let data = SdrDisplay.encode(frame)
        DispatchQueue.main.async {
          guard let self, let session, self.sessions[id] === session else {
            return result(command.reply(nil))
          }
          result(command.reply(data.map { FlutterStandardTypedData(bytes: $0) }))
        }
      }
      return
    }
    queue.async {
      do {
        let value = try Self.execute(command, on: engine)
        DispatchQueue.main.async { result(command.reply(value)) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "mpv-command", message: "Command failed", details: nil))
        }
      }
    }
  }

  private static func execute(_ command: PlayerWire.Command, on engine: MpvPlayback) throws -> Any {
    let input = command.arguments
    switch command.method {
    case "load":
      guard let items = input["items"] as? [[String: String]], let index = input["index"] as? Int,
            let play = input["play"] as? Bool, let source = input["source"] as? Int
      else { throw MpvFailure.command }
      try engine.load(items, index: index, play: play, source: source)
    case "performance": return engine.performance()
    case "snapshot":
      return engine.snapshot(evidence: input["evidence"] as? Bool == true)
    case "set":
      guard let name = input["key"] as? String, let value = input["value"] as? String,
            !["wid", "vo", "input-ipc-server", "input-ipc-client", "script", "scripts"].contains(name)
      else { throw MpvFailure.property }
      try engine.set(name, value)
      if ["referrer","user-agent","http-header-fields"].contains(name) { return "" }
      return engine.read(name)
    case "command":
      guard let args = input["args"] as? [String], let name = args.first,
            ["stop","audio-add","audio-remove","sub-add","sub-remove","sub-reload","vf","af",
             "change-list","playlist-next","playlist-prev","playlist-remove","playlist-move",
             "playlist-shuffle","playlist-unshuffle","loadfile","playlist-clear"].contains(name)
      else { throw MpvFailure.command }
      try engine.command(args)
    case "seek":
      guard let position = input["position"] as? Int, let seek = input["seek"] as? Int
      else { throw MpvFailure.command }
      try engine.seek(milliseconds: position, request: seek)
    case "screenshot":
      return FlutterStandardTypedData(bytes: try engine.screenshot())
    case "preroll":
      guard let start = input["start"] as? Bool else { throw MpvFailure.command }
      try engine.set("pause", "yes")
      guard engine.read("pause") == "yes" else { throw MpvFailure.property }
      if start {
        try engine.set("mute", "yes")
        guard engine.read("mute") == "yes" else { throw MpvFailure.property }
        try engine.set("pause", "no")
      } else if let mute = input["mute"] as? Bool {
        try engine.set("mute", mute ? "yes" : "no")
      }
      return engine.snapshot()
    default: throw MpvFailure.unsupported
    }
    return true
  }
}
#endif
