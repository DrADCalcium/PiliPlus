import Foundation

/// Exercise the same Swift event loop against a real libmpv without a
/// window server. Device-only nodes (Metal and VideoToolbox) have separate
/// smoke tests. No network access or account is used.
@main
struct PlayerIntegration {
  static func main() throws {
    let queue = DispatchQueue(label: "piliplus.mpv.test")
    var events: [[String: Any]] = []
    var overlay = MpvOverlayState()
    let subtitles = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".srt")
    try "1\n00:00:00,000 --> 00:00:03,000\nOverlay sample\n".write(to: subtitles, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: subtitles) }
    let root = FileManager.default.currentDirectoryPath + "/test/fixtures/ios/"
    let player = try queue.sync {
      try MpvPlayback(queue: queue, options: [
        "vo":"null","vid":"auto","ao":"null",
        "demuxer-lavf-o":"seg_max_retry=5,strict=experimental,allowed_extensions=ALL,protocol_whitelist=[udp,rtp,tcp,tls,data,file,http,https,crypto]"
      ]) {
        events.append($0)
        _ = overlay.merge($0)
      }
    }
    defer { queue.sync { player.close() } }

    func wait(_ label: String, _ condition: () -> Bool) {
      for _ in 0..<200 {
        if queue.sync(execute: condition) { return }
        Thread.sleep(forTimeInterval: 0.025)
      }
      let trail = queue.sync { events.suffix(10).map { ($0["event"] ?? "", $0["reason"] ?? "") } }
      preconditionFailure("timed out: \(label) \(trail)")
    }
    try queue.sync {
      try player.load([["uri":root+"sdr.mp4"]], index: 0, play: false, source: 1)
    }
    wait("first frame paused") { player.read("dwidth") == "160" && player.read("pause") == "yes" }
    try queue.sync {
      let facts = player.snapshot()
      precondition(facts["dheight"] == "96" && facts["track-list/count"] == "2")
      for key in ["video-out-params", "track-list", "audio-params"] {
        precondition((try? JSONSerialization.jsonObject(with: Data(facts[key]!.utf8))) != nil)
      }
      precondition(facts["has-alimiter"] == "yes")
      try player.set("volume", "300")
      precondition(Double(player.read("volume")) == 300)
      try player.set("af", "volume=2dB,alimiter")
      try player.set("volume","55")
      try player.command(["sub-add", subtitles.path, "select"])
      try player.set("speed","1.5")
      try player.set("pause","no")
    }
    wait("play") { (Double(player.read("time-pos")) ?? 0) > 0.45 }
    wait("overlay clock and subtitle") { overlay.rate == 1.5 && overlay.embedded == "Overlay sample" }
    try queue.sync {
      try player.set("pause","yes")
      try player.seek(milliseconds: 800, request: 2)
      try player.seek(milliseconds: 2000, request: 3)
      do { try player.seek(milliseconds: 0, request: 1); preconditionFailure("stale seek") }
      catch MpvFailure.command {}
    }
    wait("final seek") { abs((Double(player.read("time-pos")) ?? 0) - 2) < 0.09 && player.read("seeking") == "no" }
    wait("seek restart sample") { player.performance()["seekCount"] as? Int == 1 }
    wait("paused overlay can reattach") {
      overlay.rate == 0 && overlay.seek == 3 && abs((overlay.media ?? 0) - 2) < 0.09 &&
        overlay.embedded == "Overlay sample"
    }
    try queue.sync {
      let png = try player.screenshot()
      precondition(png.prefix(8) == Data([137,80,78,71,13,10,26,10]))
      precondition(Double(player.read("volume")) == 55 && Double(player.read("speed")) == 1.5)
      try player.set("aid","no")
    }
    wait("audio off") { player.read("aid") == "no" }
    try queue.sync {
      try player.set("aid","auto")
      let video = root+"pq.mp4", audio = root+"aac.mp4"
      let edl = "edl://!no_chapters;%\(video.utf8.count)%\(video);!new_stream;!no_chapters;%\(audio.utf8.count)%\(audio)"
      try player.load([["uri":edl]], index: 0, play: true, source: 2)
    }
    precondition(queue.sync { player.performance()["seekCount"] as? Int == 0 })
    wait("separate tracks") {
      player.read("audio-params/samplerate") == "48000" && player.read("dheight") == "90"
    }
    wait("captions reset on source change") { overlay.source == 2 && overlay.embedded.isEmpty }
    wait("completion") {
      events.contains { $0["event"] as? String == "completed" && $0["source"] as? Int == 2 }
    }
    try queue.sync {
      let completions = events.filter { $0["event"] as? String == "completed" }
      precondition(completions.count == 1)
      try player.load([["uri":root+"missing.mp4"]], index: 0, play: true, source: 3)
    }
    wait("redacted error") {
      events.contains { $0["event"] as? String == "error" && $0["source"] as? Int == 3 }
    }
    let listening = try queue.sync {
      try MpvPlayback(queue:queue, options:[
        "vo":"null", "vid":"no", "ao":"null", "audio-display":"no"
      ]) { _ in }
    }
    defer { queue.sync { listening.close() } }
    for generation in 1...2 {
      try queue.sync {
        try listening.load([["uri":root+"sdr.mp4", "options":"start=0.200"]],
                           index:0, play:false, source:generation)
        try listening.set("speed","1.25")
        try listening.set("pause","no")
      }
      wait("listening with no video stream") {
        listening.read("audio-params/samplerate") == "48000" &&
        (Double(listening.read("time-pos")) ?? 0) >= 0.65
      }
      try queue.sync {
        try listening.set("pause","yes")
        let state = listening.snapshot()
        precondition(state["vid"] == "no" && state["vo-configured"] != "yes")
        precondition(listening.read("video-codec").isEmpty && listening.read("dheight").isEmpty)
      }
    }
    print("Audio-only: two loads with no video or renderer")
    let count = queue.sync {
      precondition(!String(describing: events).contains("missing.mp4"))
      player.close()
      player.close()
      return events.count
    }
    Thread.sleep(forTimeInterval: 0.1)
    precondition(queue.sync { events.count == count })
    print("Swift/libmpv integration passed, \(count) events")
  }
}
