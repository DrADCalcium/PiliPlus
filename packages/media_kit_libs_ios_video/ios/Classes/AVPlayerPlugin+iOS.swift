#if os(iOS)
import AVFoundation
import AVKit
import Flutter
import UIKit

/// Channels and view factory for the system playback path. Independent of
/// `MpvSurfacePlugin`: an AVPlayerLayer is never handed to mpv.
final class AVPlayerPlugin: NSObject, FlutterPlatformViewFactory, FlutterStreamHandler {
  private enum PipEnsureResult {
    case ready(AVPlayerPictureInPicture)
    case unavailable
    case controllerUnavailable
  }

  static let viewType = "piliplus/avplayer-view"
  static let channelName = "piliplus/avplayer"
  static let eventsName = "piliplus/avplayer/events"
  /// 与 `PipPlugin` 共用的后端占用通知，避免纹理与系统画中画同时启动。
  static let pipBackendNotification = Notification.Name("piliplus.ios-pip.backend")

  private var sink: FlutterEventSink?
  private var sessions: [Int: AVPlaybackSession] = [:]
  private var wires: [Int: PlayerWire] = [:]
  private var hosts: [Int64: AVPlayerHostView] = [:]
  private var pipControllers: [Int: AVPlayerPictureInPicture] = [:]
  private var hostOrder: [Int64: UInt64] = [:]
  private var nextHostOrder: UInt64 = 0
  private var systemPiPHeld = false
  private var texturePiPHeld = false
  private var backendObserver: NSObjectProtocol?
  private var channel: FlutterMethodChannel?
  private var events: FlutterEventChannel?
  private var dash: NativeDashPlugin?
  private var viewport: FlutterMethodChannel?
  private var hud: PlayerHUDFactory?

  static func register(with registrar: FlutterPluginRegistrar, surface: MpvSurfacePlugin) -> AVPlayerPlugin {
    let plugin = AVPlayerPlugin()
    registrar.register(plugin, withId: viewType)
    let messenger = registrar.messenger()
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak plugin] call, result in
      guard let plugin else { return result(FlutterMethodNotImplemented) }
      plugin.handle(call, result: result)
    }
    let events = FlutterEventChannel(name: eventsName, binaryMessenger: messenger)
    events.setStreamHandler(plugin)
    plugin.channel = channel
    plugin.events = events
    plugin.dash = NativeDashPlugin(messenger: messenger)
    plugin.viewport = VideoViewport.register(messenger)
    plugin.hud = PlayerHUDFactory(registrar) { [weak plugin] id in
      plugin?.sessions[id]?.sdrFrame()
    }
    plugin.hud?.restore = { [weak plugin, weak surface] id, hud in
      if id < 0 { surface?.restoreOverlay(hud, key: id) }
      else if let player = plugin?.sessions[id]?.player { hud.observe(player) }
    }
    plugin.observePiPBackend()
    return plugin
  }

  deinit {
    if let backendObserver {
      NotificationCenter.default.removeObserver(backendObserver)
    }
    for session in sessions.values { session.release() }
    for coordinator in Array(pipControllers.values) {
      coordinator.invalidate(emit: false, reason: .release)
    }
  }

  // MARK: View factory

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    let host = AVPlayerHostView(frame: frame)
    host.onReadyForDisplay = { [weak self, weak host] session, ready in
      guard let self else { return }
      self.send(["session": session, "event": "layer", "readyForDisplay": ready])
      if let host {
        self.hostReadyChanged(host, sessionId: session, ready: ready)
      }
    }
    host.onWindowChanged = { [weak self] host in
      self?.hostWindowChanged(host)
    }
    hosts[viewId] = host
    return AVPlayerPlatformView(host: host, viewId: viewId, arguments: args) { [weak self] id in
      DispatchQueue.main.async { self?.dropHost(id) }
    }
  }

  @objc func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  private func dropHost(_ viewId: Int64) {
    hostOrder.removeValue(forKey: viewId)
    guard let host = hosts.removeValue(forKey: viewId) else { return }
    let bound = host.boundSession
    if let bound {
      invalidatePiP(
        for: bound, expectedHost: host, reason: .viewUnbound, emit: true)
    }
    host.bind(nil)
    guard let bound else { return }
    // 会话已重绑到其他宿主时不能误释放，只由最后一个离场宿主清理。
    guard !hosts.values.contains(where: { $0.boundSession == bound }) else {
      refreshPipLayer(for: bound)
      return
    }
    invalidatePiP(for: bound, reason: .release, emit: false)
    // A versioned session is released by its owner, never by a stale UIView.
    if wires[bound] == nil { sessions.removeValue(forKey: bound)?.release() }
  }

  // MARK: Picture in Picture

  private func observePiPBackend() {
    backendObserver = NotificationCenter.default.addObserver(
      forName: Self.pipBackendNotification, object: nil, queue: .main
    ) { [weak self] notification in
      guard let self,
        let info = notification.userInfo,
        info["backend"] as? String == "texture",
        let held = info["held"] as? Bool
      else { return }
      self.texturePiPHeld = held
    }
    NotificationCenter.default.post(
      name: Self.pipBackendNotification, object: nil,
      userInfo: ["backend": "system", "held": false])
  }

  private func postSystemHeld(_ held: Bool) {
    guard held != systemPiPHeld else { return }
    systemPiPHeld = held
    NotificationCenter.default.post(
      name: Self.pipBackendNotification, object: nil,
      userInfo: ["backend": "system", "held": held])
  }

  private func currentHost(for session: AVPlaybackSession) -> AVPlayerHostView? {
    var best: (AVPlayerHostView, UInt64)?
    for (viewId, host) in hosts {
      guard host.boundSession == session.id,
        host.playerLayer.player === session.player
      else { continue }
      let order = hostOrder[viewId] ?? 0
      if best == nil || order > best!.1 {
        best = (host, order)
      }
    }
    return best?.0
  }

  private func isHostReady(_ host: AVPlayerHostView, session: AVPlaybackSession) -> Bool {
    !session.released
      && session.player.currentItem != nil
      && host.boundSession == session.id
      && host.playerLayer.player === session.player
      && host.window != nil
      && host.bounds.width > 0
      && host.bounds.height > 0
      && host.playerLayer.isReadyForDisplay
  }

  private func hostReadyChanged(_ host: AVPlayerHostView, sessionId: Int, ready: Bool) {
    guard sessions[sessionId] != nil else { return }
    refreshPipLayer(for: sessionId)
  }

  private func hostWindowChanged(_ host: AVPlayerHostView) {
    guard let sessionId = host.boundSession, sessions[sessionId] != nil else { return }
    if host.window == nil {
      invalidatePiP(
        for: sessionId, expectedHost: host, reason: .viewUnbound, emit: true)
    } else {
      refreshPipLayer(for: sessionId)
    }
  }

  private func invalidatePiP(
    for sessionId: Int, expectedHost: AVPlayerHostView? = nil,
    reason: AVPlayerPictureInPicture.StopReason, emit: Bool
  ) {
    guard let coordinator = pipControllers[sessionId] else { return }
    if let expectedHost, coordinator.host !== expectedHost { return }
    coordinator.invalidate(emit: emit, reason: reason)
    if pipControllers[sessionId] === coordinator {
      pipControllers.removeValue(forKey: sessionId)
    }
  }

  private func refreshPipLayer(for sessionId: Int) {
    guard let session = sessions[sessionId], !session.released else {
      invalidatePiP(for: sessionId, reason: .release, emit: false)
      return
    }
    guard let coordinator = pipControllers[sessionId] else { return }
    guard let host = currentHost(for: session),
      coordinator.matches(session: session, host: host)
    else {
      invalidatePiP(for: sessionId, reason: .layerChanged, emit: true)
      return
    }
  }

  private func ensurePipCoordinator(for sessionId: Int) -> PipEnsureResult {
    guard let session = sessions[sessionId], !session.released else { return .unavailable }
    guard let host = currentHost(for: session) else {
      invalidatePiP(for: sessionId, reason: .layerChanged, emit: true)
      return .unavailable
    }
    if let coordinator = pipControllers[sessionId] {
      if coordinator.matches(session: session, host: host) {
        return .ready(coordinator)
      }
      invalidatePiP(for: sessionId, reason: .layerChanged, emit: true)
    }
    guard isHostReady(host, session: session) else { return .unavailable }
    guard
      let coordinator = AVPlayerPictureInPicture(
        session: session,
        host: host,
        emit: { [weak self] event in
          guard let self else { return }
          var values = event
          values["conflict"] = self.texturePiPHeld
          self.send(values)
        },
        onInvalidated: { [weak self] invalidated in
          guard let self else { return }
          if self.pipControllers[sessionId] === invalidated {
            self.pipControllers.removeValue(forKey: sessionId)
          }
        },
        onHoldingChanged: { [weak self] held in
          self?.postSystemHeld(held)
        }
      )
    else { return .controllerUnavailable }
    pipControllers[sessionId] = coordinator
    return .ready(coordinator)
  }

  // MARK: Events

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    sink = events
    for wire in Array(wires.values) {
      for event in wire.snapshot() { events(event) }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func send(_ event: [String: Any]) {
    if event["event"] as? String != "buffer",
       let id = event["session"] as? Int, let overlay = PlayerHUD.active(id),
       let player = sessions[id]?.player { overlay.observe(player) }
    if let id = event["session"] as? Int, let w = event["width"] as? Int, let h = event["height"] as? Int {
      for host in hosts.values where host.boundSession == id {
        (host.superview as? VideoViewport)?.setVideoSize(CGSize(width: w, height: h))
      }
    }
    if let id = event["session"] as? Int, let wire = wires[id] {
      if let event = wire.event(event) { sink?(event) }
    } else {
      sink?(event)
    }
  }

  // MARK: Methods

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    if call.method == "negotiate" {
      return result(["protocolVersion": PlayerWire.version,
                     "capabilities": ["avPlayer", "reattach", "snapshot"]])
    }
    if call.method == "dispatch" {
      guard let cmd = PlayerWire.Command(args) else {
        return result(FlutterError(code: "protocol", message: "播放器协议不匹配", details: nil))
      }
      let id = cmd.handle
      if cmd.method == "open" {
        guard wires[id] == nil, sessions[id] == nil,
          !wires.values.contains(where: { $0.sessionId == cmd.sessionId }),
          let wire = PlayerWire(cmd)
        else { return result(cmd.reply(false)) }
        wires[id] = wire
      } else if cmd.method == "release", wires[id] == nil {
        return result(cmd.reply(nil))
      } else if wires[id]?.accept(cmd) != true {
        return result(cmd.reply(false))
      }
      var arguments = cmd.arguments
      arguments["session"] = id
      if cmd.method == "open" {
        arguments["start"] = Double(intArg(arguments["startMs"]) ?? 0) / 1000
        arguments["timeout"] = Double(intArg(arguments["timeoutMs"]) ?? 15000) / 1000
      }
      execute(cmd.method, args: arguments) { [weak self] value in
        if cmd.method == "release" || (cmd.method == "open" && value as? Bool != true) {
          self?.wires.removeValue(forKey: id)
        }
        if let error = value as? FlutterError { return result(error) }
        if let value, value as AnyObject === FlutterMethodNotImplemented {
          return result(FlutterMethodNotImplemented)
        }
        result(cmd.reply(value))
      }
      return
    }
    if let id = intArg(args["session"]), wires[id] != nil { return result(false) }
    execute(call.method, args: args, result: result)
  }

  private func execute(_ method: String, args: [String: Any], result: @escaping FlutterResult) {
    let id = intArg(args["session"])
    let session = id.flatMap { sessions[$0] }
    switch method {
    case "open":
      guard let id else {
        return result(FlutterError(code: "args", message: "缺少参数", details: nil))
      }
      let pathArg = args["path"]
      let manifestArg = args["manifestUrl"]
      guard pathArg != nil || manifestArg != nil else {
        return result(FlutterError(code: "args", message: "缺少参数", details: nil))
      }
      guard (pathArg != nil) != (manifestArg != nil) else {
        return result(FlutterError(code: "args", message: "只能提供一种输入", details: nil))
      }
      if pathArg != nil {
        guard let path = pathArg as? String, !path.isEmpty else { return result(false) }
        result(open(id: id, path: path, args: args))
      } else {
        guard let raw = manifestArg as? String,
          let manifestURL = validatedLocalManifestURL(raw)
        else { return result(false) }
        result(open(id: id, url: manifestURL, args: args))
      }
    case "attach":
      guard let session, !session.released, let viewId = int64Arg(args["view"]),
        let host = hosts[viewId]
      else { return result(false) }
      if let oldId = host.boundSession, oldId != session.id {
        invalidatePiP(for: oldId, expectedHost: host, reason: .layerChanged, emit: true)
        host.bind(nil)
        if !hosts.values.contains(where: { $0.boundSession == oldId }) {
          invalidatePiP(for: oldId, reason: .release, emit: false)
          sessions.removeValue(forKey: oldId)?.release()
        } else {
          refreshPipLayer(for: oldId)
        }
      }
      if wires[session.id] != nil {
        for previous in hosts.values where previous !== host && previous.boundSession == session.id {
          previous.bind(nil)
        }
      }
      host.bind(session)
      nextHostOrder += 1
      hostOrder[viewId] = nextHostOrder
      refreshPipLayer(for: session.id)
      result(true)
    case "play": session?.play(); result(session != nil)
    case "pause": session?.pause(); result(session != nil)
    case "rate":
      session?.setRate(Float(doubleArg(args["rate"]) ?? 1))
      if let session { PlayerHUD.active(session.id)?.observe(session.player) }
      result(session != nil)
    case "volume":
      session?.setVolume(Float(doubleArg(args["volume"]) ?? 1)); result(session != nil)
    case "seek":
      guard let session, let position = intArg(args["position"]), position >= 0 else {
        return result(false)
      }
      session.seek(milliseconds: position) { [weak session] finished in
        if finished, let session { PlayerHUD.active(session.id)?.observe(session.player) }
        result(finished)
      }
    case "screenshot":
      guard let session, let pixel = session.sdrFrame() else { return result(nil) }
      DispatchQueue.global(qos: .userInitiated).async { [weak session] in
        let png = SdrDisplay.encode(pixel)
        DispatchQueue.main.async {
          guard let session, !session.released else { return result(nil) }
          result(png.map { FlutterStandardTypedData(bytes: $0) })
        }
      }
    case "audio":
      guard let session, let index = intArg(args["index"]) else { return result(false) }
      result(session.selectAudio(index: index))
    case "fit":
      guard let id else { return result(nil) }
      let fit = args["fit"] as? String ?? "contain"
      for host in hosts.values where host.boundSession == id { host.setGravity(fit) }
      result(nil)
    case "playbackHealth":
      guard let session else { return result(nil) }
      var health = session.playbackHealth()
      health["layerReady"] = hosts.values.contains {
        $0.boundSession == session.id && $0.playerLayer.player === session.player
          && $0.playerLayer.isReadyForDisplay
      }
      result(health)
    case "performance": result(session?.performance())
    case "evidence":
      guard let session else {
        return result(
          FlutterError(code: "session", message: "系统播放器会话不存在", details: nil))
      }
      var values = session.evidence()
      values["boundLayers"] = hosts.values.filter { $0.boundSession == id }.count
      values["activeViews"] = hosts.values.filter { isHostReady($0, session: session) }.count
      values["attachment"] = hosts.compactMap { view, host in
        host.boundSession == id ? hostOrder[view] : nil
      }.max().map { NSNumber(value:$0) } ?? NSNumber(value:0)
      values["layerReady"] =
        hosts.values.first { $0.boundSession == id }?.playerLayer.isReadyForDisplay ?? false
      result(values)
    case "pipState":
      guard let session, let id else {
        return result(
          FlutterError(code: "session", message: "系统播放器会话不存在", details: nil))
      }
      let ensured = ensurePipCoordinator(for: id)
      var values: [String: Any]
      switch ensured {
      case .ready(let coordinator):
        values = coordinator.snapshot()
      case .controllerUnavailable:
        values = AVPlayerPictureInPicture.idleSnapshot(available: false)
      case .unavailable:
        values = AVPlayerPictureInPicture.idleSnapshot(
          available: AVPictureInPictureController.isPictureInPictureSupported())
      }
      values["layerReady"] =
        currentHost(for: session).map { isHostReady($0, session: session) } ?? false
      values["conflict"] = texturePiPHeld
      result(values)
    case "pipStart":
      guard let session, let id else { return result(false) }
      guard AVPictureInPictureController.isPictureInPictureSupported() else {
        send([
          "session": id, "event": "pipError", "code": "unsupported",
          "message": "此设备不支持画中画",
        ])
        return result(false)
      }
      if texturePiPHeld {
        send([
          "session": id, "event": "pipError", "code": "conflict",
          "message": "请先退出纹理画中画",
        ])
        return result(false)
      }
      switch ensurePipCoordinator(for: id) {
      case .controllerUnavailable:
        send([
          "session": id, "event": "pipError", "code": "controller",
          "message": "画中画控制器无法创建",
        ])
        return result(false)
      case .unavailable:
        send([
          "session": id, "event": "pipError", "code": "layer",
          "message": "当前视频图层尚未就绪",
        ])
        return result(false)
      case .ready(let coordinator):
        guard let host = currentHost(for: session),
          isHostReady(host, session: session)
        else {
          send([
            "session": id, "event": "pipError", "code": "layer",
            "message": "当前视频图层尚未就绪",
          ])
          return result(false)
        }
        result(coordinator.requestStart())
      }
    case "pipRestoreResult":
      guard let id, let session, !session.released,
        let requestId = intArg(args["requestId"]),
        let restored = args["restored"] as? Bool,
        let coordinator = pipControllers[id]
      else { return result(false) }
      result(coordinator.confirmRestore(requestId: requestId, restored: restored))
    case "pipStop":
      guard let id, session != nil else { return result(false) }
      if let coordinator = pipControllers[id] {
        result(coordinator.requestStop(reason: .app))
      } else {
        postSystemHeld(false)
        result(true)
      }
    case "release":
      if let id { release(id) }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func intArg(_ value: Any?) -> Int? {
    if let value = value as? Int { return value }
    return (value as? NSNumber)?.intValue
  }

  private func int64Arg(_ value: Any?) -> Int64? {
    if let value = value as? Int64 { return value }
    if let value = value as? Int { return Int64(value) }
    return (value as? NSNumber)?.int64Value
  }

  private func doubleArg(_ value: Any?) -> Double? {
    if let value = value as? Double { return value }
    return (value as? NSNumber)?.doubleValue
  }

  /// 本地文件仍走原来的 `path`；`manifestUrl` 只接受 Dart 登记服务生成的
  /// 本机回环清单，其他远程地址一律拒绝。两种输入共用同一个会话打开路径。
  private func open(id: Int, path: String, args: [String: Any]) -> Bool {
    guard !path.isEmpty else { return false }
    let url = URL(fileURLWithPath: path)
    guard url.isFileURL, FileManager.default.isReadableFile(atPath: url.path) else {
      return false
    }
    return open(id: id, url: url, args: args)
  }

  /// 只放行 `http://127.0.0.1:<1..65535>/<64 位小写十六进制令牌>/master.m3u8`，
  /// 并要求原始串与规范化结果逐字符一致，拒绝凭据、查询串、片段、转义和路径变体。
  func validatedLocalManifestURL(_ raw: String) -> URL? {
    guard !raw.isEmpty,
      let components = URLComponents(string: raw),
      components.scheme == "http",
      components.host == "127.0.0.1",
      components.user == nil,
      components.password == nil,
      components.query == nil,
      components.fragment == nil,
      components.percentEncodedUser == nil,
      components.percentEncodedPassword == nil,
      components.percentEncodedQuery == nil,
      components.percentEncodedFragment == nil,
      let port = components.port,
      (1...65535).contains(port)
    else { return nil }
    let path = components.percentEncodedPath
    guard path.hasPrefix("/"), path.hasSuffix("/master.m3u8") else { return nil }
    let token = path.dropFirst().dropLast("/master.m3u8".count)
    guard token.utf8.count == 64,
      token.utf8.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) })
    else { return nil }
    let canonical = "http://127.0.0.1:\(port)/\(token)/master.m3u8"
    guard raw == canonical,
      let url = components.url,
      url.absoluteString == raw,
      url.scheme == "http",
      url.host == "127.0.0.1",
      url.port == port,
      url.user == nil,
      url.password == nil,
      url.query == nil,
      url.fragment == nil,
      url.path == "/\(token)/master.m3u8"
    else { return nil }
    return url
  }

  private func open(id: Int, url: URL, args: [String: Any]) -> Bool {
    release(id)
    let session = AVPlaybackSession(id: id) { [weak self] event in
      guard let self else { return }
      self.send(event)
      if event["event"] as? String == "error" {
        self.invalidatePiP(for: id, reason: .failure, emit: true)
      }
    }
    sessions[id] = session
    let start = doubleArg(args["start"])
    let timeout = doubleArg(args["timeout"]) ?? 15
    let rate = wires[id] == nil ? nil : doubleArg(args["sdrCaptureRate"])
    session.open(url: url, start: start, timeout: timeout, sdrCaptureRate: rate)
    return true
  }

  private func release(_ id: Int) {
    for host in hosts.values where host.boundSession == id { host.bind(nil) }
    invalidatePiP(for: id, reason: .release, emit: false)
    sessions.removeValue(forKey: id)?.release()
  }
}
#endif
