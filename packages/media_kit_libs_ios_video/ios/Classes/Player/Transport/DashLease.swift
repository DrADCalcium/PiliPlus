import Foundation

/// Channel-independent lease. Validate all tables and bind a port off-main.
/// No URI from the master is allowed to escape this fixed resource directory.
final class DashLease {
  typealias Renewal = (Bool) async throws -> [DashEndpoint]
  private let server: DashServer
  private let http: DashHTTP
  private let tracks: [DashMedia]
  var manifest: String { server.manifest }

  static func endpoints(_ raw: Any?) throws -> [DashEndpoint] {
    guard let items = raw as? [[String: Any]], (1...6).contains(items.count) else {
      throw DashError.requestInvalid
    }
    return try items.map {
      guard let address = $0["address"] as? String,
            let headers = $0["headers"] as? [String: String] else { throw DashError.requestInvalid }
      return try DashEndpoint(address: address, headers: headers)
    }
  }

  private static func checkMaster(_ master: String) throws {
    guard master.utf8.count <= 4096 else { throw DashError.resource }
    var lines = master.components(separatedBy: "\n")
    if lines.count == 5 {
      // Audio-only playback must never request the video rendition. Accept
      // only a single local audio playlist and the codecs we can describe.
      let pattern = #"^#EXT-X-STREAM-INF:BANDWIDTH=[1-9][0-9]*,CODECS="(mp4a\.40\.([1-5]|29)|fLaC|ec-3)"$"#
      guard lines[0] == "#EXTM3U", lines[1] == "#EXT-X-VERSION:7",
            lines[2].range(of: pattern, options: .regularExpression) != nil,
            lines[3] == "audio.m3u8", lines[4].isEmpty else { throw DashError.resource }
      return
    }
    if lines.count == 7, lines[2] == "#EXT-X-INDEPENDENT-SEGMENTS" { lines.remove(at: 2) }
    // Only allow the local audio rendition. An E-AC-3 JOC complexity
    // index is an unsigned byte, a plain channel count is in 1...8.
    let audio = #"^#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="audio",LANGUAGE="und",DEFAULT=YES,AUTOSELECT=YES,(CHANNELS="([1-8]|([1-9]|[1-9][0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])/JOC)",)?URI="audio\.m3u8"$"#
    guard lines.count == 6, lines[0] == "#EXTM3U",
          ["#EXT-X-VERSION:7","#EXT-X-VERSION:8","#EXT-X-VERSION:10"].contains(lines[1]),
          lines[2].range(of: audio, options: .regularExpression) != nil,
          lines[3].hasPrefix("#EXT-X-STREAM-INF:BANDWIDTH="),
          lines[3].hasSuffix(",AUDIO=\"audio\""), !lines[3].contains("URI="),
          lines[3].utf8.allSatisfy({ $0 >= 32 && $0 < 127 }),
          lines[4] == "video.m3u8", lines[5].isEmpty else { throw DashError.resource }
  }

  init(_ input: [String: Any], renew: @escaping Renewal,
       failure: @escaping (DashRequestFailure) -> Void) throws {
    guard let lists = input["manifests"] as? [String: String],
          let master = lists["master.m3u8"] else { throw DashError.requestInvalid }
    try Self.checkMaster(master)
    let http = DashHTTP()
    do {
      let mime = "application/vnd.apple.mpegurl"
      var resources: [String: DashResource] = ["master.m3u8": .fixed(Data(master.utf8), mime)]
      var tracks: [DashMedia] = []
      let offline = input["offline"] as? Bool == true
      for name in ["video", "audio"] {
        guard let raw = input[name] as? [String: Any], let original = raw["original"] as? Data,
              let normalized = raw["initialization"] as? Data,
              !normalized.isEmpty, normalized.count <= 4 << 20,
              let sidx = raw["index"] as? Data else { throw DashError.resource }
        func number(_ key: String) throws -> Int {
          guard let value = raw[key] as? Int, value >= 0 else { throw DashError.resource }
          return value
        }
        let identity = try DashSourceIdentity(total: number("total"), initialization: original,
          initOffset: number("initOffset"), sidx: sidx, indexOffset: number("indexOffset"))
        let index = try DashIndex(sidx: sidx, start: number("indexOffset"), trackID: number("trackId"),
          scale: number("timescale"), pts: number("pts"), dts: number("dts"),
          defaultDuration: number("duration"), defaultSize: number("size"), defaultFlags: number("flags"),
          isVideo: name == "video")
        guard index.fragments.count == (try number("count")), let last = index.fragments.last,
              last.start + last.length - 1 == (try number("last")) else { throw DashError.contentMismatch }
        let path = raw["path"] as? String
        guard offline == (path != nil), offline == (raw["endpoints"] == nil) else {
          throw DashError.requestInvalid
        }
        let media = try DashMedia(index: index, identity: identity,
          endpoints: offline ? [] : Self.endpoints(raw["endpoints"]), read: http.read,
          renew: { try await renew(name == "video") }, path: path)
        tracks.append(media)
        resources["\(name)-init.mp4"] = .fixed(normalized, "\(name)/mp4")
        for i in index.fragments.indices { resources["\(name)-\(i).m4s"] = .segment(media, i) }
      }
      let target = max(tracks[0].index.target, tracks[1].index.target)
      for (i, prefix) in ["video","audio"].enumerated() {
        let path = "\(prefix).m3u8"
        let text = try tracks[i].index.playlist(prefix: prefix, target: target)
        guard text == lists[path] else { throw DashError.contentMismatch }
        resources[path] = .fixed(Data(text.utf8), mime)
      }
      server = try DashServer(resources: resources, failure: failure)
      self.http = http
      self.tracks = tracks
    } catch {
      http.close()
      throw error
    }
  }

  func trim() {
    for media in tracks { Task { await media.trim() } }
  }

  func seek() async {
    server.cancel(closing: false)
    for media in tracks { await media.cancel(closing: false) }
  }

  func close() {
    server.cancel(closing: true)
    http.close()
    for media in tracks { Task { await media.cancel(closing: true) } }
  }
}
