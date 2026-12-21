import Foundation

/// A render context must be freed while the mpv instance is alive.
protocol MpvFrameSink: AnyObject {
  func resize(width: Int, height: Int)
  func close()
}

/// Sole owner of mpv_wait_event and mpv_terminate_destroy for one handle.
/// All methods execute on the surface plugin's serial queue, including teardown.
/// Render callbacks have a separate queue so they can unblock mpv commands.
final class MpvPlayback {
  let library: MpvLibrary
  let handle: OpaquePointer
  private let queue: DispatchQueue
  private let emit: ([String: Any]) -> Void
  private let wake: DispatchSourceUserDataAdd
  private var tick: DispatchSourceTimer?
  private var closed = false
  private var loaded = false
  private var last = [String: String]()
  private var generation = 0
  private var lastSeek = 0
  private var observedSeek: Int?
  private var timing = PlayerTiming()
  private var failure: String?
  private var finished = false
  private let edr: Bool
  var sink: MpvFrameSink?

  private static let properties = [
    "pause", "mute", "speed", "volume", "duration", "core-idle", "paused-for-cache",
    "eof-reached", "seeking", "video-out-params", "audio-params", "track-list",
    "sub-text", "secondary-sub-text", "vid", "aid", "sid", "vo-configured",
  ]
  private static let status = [
    "time-pos", "demuxer-cache-time", "pause", "paused-for-cache", "seeking",
    "core-idle", "eof-reached", "speed", "volume", "mute", "duration",
  ]
  private static let details = [
    "audio-params", "video-out-params", "track-list", "track-list/count", "aid", "vid",
    "sid", "dwidth", "dheight", "width", "height", "video-rotate", "hwdec-current",
    "video-codec", "audio-codec-name", "current-vo", "vo-configured", "container-fps",
    "estimated-vf-fps", "video-frame-info/picture-type", "af", "glsl-shaders", "sub-delay",
  ]
  private static let colors = ["video-params", "video-out-params", "video-target-params"].flatMap { group in
    ["primaries", "gamma", "colormatrix", "pixelformat", "hw-pixelformat", "max-luma", "max-cll"]
      .map { group + "/" + $0 }
  }
  private static let progress = [
    "estimated-frame-number", "frame-drop-count", "decoder-frame-drop-count",
    "mistimed-frame-count", "vo-delayed-frame-count", "avsync", "display-fps",
  ]

  init(queue: DispatchQueue, options: [String: String], emit: @escaping ([String: Any]) -> Void) throws {
    let api = try MpvLibrary()
    guard let mpv = api.create() else { throw MpvFailure.initialize }
    self.library = api
    self.handle = mpv
    self.queue = queue
    self.emit = emit
    edr = options["vo"] == "gpu-next"
    wake = DispatchSource.makeUserDataAddSource(queue: queue)
    wake.setEventHandler { [weak self] in self?.drain() }
    wake.resume()
    do {
      var settings = [
        "config": "no", "input-default-bindings": "no",
        "terminal": "no", "idle": "yes", "pause": "yes", "keep-open": "yes",
        "vid": "no", "audio-display": "no", "network-timeout": "5",
        "volume-max": "300", "prefetch-playlist": "yes", "osd-level": "0", "sub-ass": "no",
        "sub-visibility": "no", "secondary-sub-visibility": "no",
        "subs-fallback": "yes", "subs-with-matching-audio": "yes",
      ]
      // Mpv.framework is built without scripting. Its missing optional
      // load-scripts switch must not prevent the client from starting.
      _ = api.setOption(mpv, "load-scripts", "no")
      for (key, value) in options { settings[key] = value }
      for (key, value) in settings {
        guard !key.utf8.contains(0), !value.utf8.contains(0) else { throw MpvFailure.property }
        let status = api.setOption(mpv, key, value)
        if status < 0 {
          let label = key.range(of: "^[a-z0-9-]{1,64}$", options: .regularExpression) != nil ? key : "unknown"
          throw MpvFailure.option(label, status)
        }
      }
      guard api.initialize(mpv) >= 0 else { throw MpvFailure.initialize }
      _ = api.log(mpv, "error")
      for (i, name) in Self.properties.enumerated() {
        // String mode lets libmpv suppress unchanged notifications. NONE
        // fires on every possible dependency change, including video frames.
        guard api.observe(mpv, UInt64(i + 1), name, 1) >= 0 else { throw MpvFailure.observe(name) }
      }
      api.wakeup(mpv, { context in
        guard let context else { return }
        let player = Unmanaged<MpvPlayback>.fromOpaque(context).takeUnretainedValue()
        player.wake.add(data: 1)
      }, Unmanaged.passUnretained(self).toOpaque())
    } catch {
      close()
      throw error
    }
  }

  func close() {
    guard !closed else { return }
    closed = true
    library.wakeup(handle, nil, nil)
    wake.cancel()
    tick?.cancel()
    tick = nil
    sink?.close()
    sink = nil
    library.destroy(handle)
  }

  private func send(_ name: String, _ fields: [String: Any] = [:]) {
    guard !closed, generation > 0 else { return }
    var raw = fields
    raw["event"] = name
    raw["source"] = generation
    raw["seek"] = lastSeek
    emit(raw)
  }

  func read(_ name: String) -> String {
    closed ? "" : library.string(handle, name)
  }

  func set(_ key: String, _ value: String) throws {
    guard !closed, !key.utf8.contains(0), !value.utf8.contains(0),
          library.setProperty(handle, key, value) >= 0 else { throw MpvFailure.property }
  }

  func command(_ args: [String]) throws {
    guard !closed else { throw MpvFailure.closed }
    try library.command(handle, args)
  }

  func load(_ entries: [[String: String]], index: Int, play: Bool, source: Int) throws {
    guard source > generation, entries.indices.contains(index) else { throw MpvFailure.command }
    if generation > 0 {
      try command(["stop"])
      // Discard queued events for the old item before assigning the next id.
      while let ptr = library.wait(handle, 0), ptr.load(as: MpvLibrary.Event.self).id != 0 {}
    }
    generation = source
    lastSeek = 0
    observedSeek = nil
    timing = PlayerTiming()
    loaded = false
    finished = false
    failure = nil
    last.removeAll()
    updateClock(false)
    try set("pause", "yes")
    for (i, item) in entries.enumerated() {
      guard let url = item["uri"], !url.isEmpty else { throw MpvFailure.command }
      var args = ["loadfile", url, i == 0 ? "replace" : "append"]
      if let extras = item["options"], !extras.isEmpty {
        if library.version() >= 0x20003 { args.append("-1") }
        args.append(extras)
      }
      try command(args)
    }
    if index != 0 { try set("playlist-pos", String(index)) }
    if play { try set("pause", "no") }
  }

  func seek(milliseconds: Int, request: Int) throws {
    guard request > lastSeek, milliseconds >= 0 else { throw MpvFailure.command }
    let start = DispatchTime.now().uptimeNanoseconds
    try command(["seek", String(Double(milliseconds) / 1000), "absolute+exact"])
    timing.begin(request, now: start)
    observedSeek = nil
    lastSeek = request
    finished = false
  }

  func performance() -> [String: Any] {
    var data = timing.values
    for key in ["frame-drop-count", "decoder-frame-drop-count", "mistimed-frame-count",
                "vo-delayed-frame-count", "avsync", "estimated-vf-fps", "container-fps"] {
      if let value = Double(read(key)), value.isFinite, value >= 0 || key == "avsync" {
        data[key] = value
      }
    }
    return data
  }

  func screenshot() throws -> Data {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
    defer { try? FileManager.default.removeItem(at: url) }
    try command(["screenshot-to-file", url.path, "video"])
    return try Data(contentsOf: url, options: .mappedIfSafe)
  }

  // A transient debug property can be large. Only forward the fresh pass
  // descriptions consumed by the Dolby reshaping check, never profiler data.
  private func passes() -> String {
    guard let data = read("vo-passes").data(using: .utf8),
          let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let fresh = raw["fresh"] as? [[String: Any]] else { return "" }
    let items = fresh.compactMap { ($0["desc"] as? String).map { ["desc": $0] } }
    guard let bytes = try? JSONSerialization.data(withJSONObject: ["fresh": items]) else { return "" }
    return String(data: bytes, encoding: .utf8) ?? ""
  }

  func snapshot(evidence: Bool = false) -> [String: String] {
    var values = [String: String]()
    for key in Self.status + Self.details + Self.colors + Self.progress {
      values[key] = read(key)
    }
    values["has-alimiter"] = MpvLibrary.hasAudioLimiter ? "yes" : "no"
    if edr && evidence { values["vo-passes"] = passes() }
    return values
  }

  private func updateClock(_ playing: Bool) {
    if !playing {
      tick?.cancel()
      tick = nil
      return
    }
    guard tick == nil else { return }
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now() + .milliseconds(250), repeating: .milliseconds(250),
                   leeway: .milliseconds(20))
    timer.setEventHandler { [weak self] in self?.publish(details: false) }
    timer.resume()
    tick = timer
  }

  private func publish(details: Bool, cues: Bool = false) {
    guard !closed, generation > 0 else { return }
    var values = [String: String]()
    if details {
      values = snapshot()
      if let w = Int(values["dwidth"] ?? ""), let h = Int(values["dheight"] ?? ""), w > 0 && h > 0 {
        sink?.resize(width: w, height: h)
      }
    } else {
      for name in Self.status { values[name] = read(name) }
    }
    if cues {
      for name in ["sub-text", "secondary-sub-text"] { values[name] = read(name) }
    }
    let eof = values["eof-reached"] == "yes"
    let active = loaded && !eof && values["pause"] == "no"
    values["playing"] = active ? "yes" : "no"
    values["loaded"] = loaded ? "yes" : "no"
    updateClock(active && values["paused-for-cache"] != "yes")
    let delta = values.filter { last[$0.key] != $0.value }
    for (key, value) in delta { last[key] = value }
    if !delta.isEmpty { send("snapshot", ["properties": delta]) }
    if loaded && eof && !finished {
      finished = true
      send("completed")
    } else if !eof && loaded { finished = false }
  }

  private func drain() {
    guard !closed else { return }
    var changed = false, details = false, subtitles = false
    while let pointer = library.wait(handle, 0) {
      let event = pointer.load(as: MpvLibrary.Event.self)
      if event.id == 0 { break }
      switch event.id {
      case 2: // LOG_MESSAGE. Never forward raw libmpv log messages.
        if let text = event.data?.load(as: MpvLibrary.Log.self).message {
          let message = String(cString: text)
          if let code = ["401", "403", "404", "410"].first(where: { message.contains("HTTP error " + $0) }) {
            failure = "expired" + code
          } else if message.contains("Could not open codec") || message.contains("Failed to initialize decoder") {
            failure = "codec"
          } else if failure == nil && (message.contains("Failed to open https:") ||
                      message.contains("ffurl_read returned") || message.contains("HTTP error")) {
            failure = "network"
          }
        }
      case 7: // END_FILE. A normal stop/replacement must never count as EOF.
        if let end = event.data?.load(as: MpvLibrary.End.self) {
          loaded = false
          updateClock(false)
          if end.reason == 4 { send("error", ["reason": failure ?? (end.error == -13 ? "network" : "container")]) }
          if end.reason == 0 && !finished {
            finished = true
            send("completed")
          }
        }
        changed = true
      case 8: // FILE_LOADED
        loaded = true
        changed = true
        details = true
        subtitles = true
        send("ready")
      case 21: // MPV_EVENT_PLAYBACK_RESTART, not the command acknowledgement
        if let observedSeek, observedSeek == lastSeek, read("seeking") == "no" {
          timing.finish(observedSeek, success: true)
          self.observedSeek = nil
        }
        changed = true
        details = true
      case 17, 18, 24: // reconfiguration, queue overflow
        changed = true
        details = true
      case 20:
        observedSeek = lastSeek
        changed = true
      case 22: // property change
        changed = true
        let index = Int(truncatingIfNeeded: event.observer) - 1
        if Self.properties.indices.contains(index) {
          let name = Self.properties[index]
          if name.hasSuffix("sub-text") { subtitles = true }
          if !Self.status.contains(name) && !name.hasSuffix("sub-text") { details = true }
        }
      default: break
      }
    }
    if changed { publish(details: details, cues: subtitles) }
  }
}
