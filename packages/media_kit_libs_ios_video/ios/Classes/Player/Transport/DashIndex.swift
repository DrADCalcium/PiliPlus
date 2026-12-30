import Foundation

/// A small closed set shared with DashFailureKind. Never propagate an upstream
/// response, URL, token, local path or NSError into the Flutter event stream.
enum DashError: Error, Equatable {
  enum Check: String {
    case timing, layout, identity, range
  }

  case mismatch(Check)
  case contentMismatch, resource, limit, requestInvalid, invalidResponse
  case upstreamStatus(Int), upstreamTimeout, upstreamUnavailable, renewalFailed
  case cancelled, closed, localServer

  var kind: String {
    if case .mismatch = self { return "contentMismatch" }
    if case .upstreamStatus = self { return "upstreamStatus" }
    return String(describing: self)
  }
}

private func checked(_ a: Int, plus b: Int) throws -> Int {
  let (sum, overflow) = a.addingReportingOverflow(b)
  guard !overflow, sum >= 0 else { throw DashError.contentMismatch }
  return sum
}

private struct Box {
  let name: String
  let start: Int
  let payload: Int
  let end: Int
}

/// Read a bounded prefix, allowing the final mdat payload to stay upstream.
private struct BoxReader {
  let data: Data
  var position: Int
  let end: Int

  init(_ data: Data, _ box: Box? = nil, length: Int? = nil) {
    self.data = data
    position = box?.payload ?? 0
    end = box?.end ?? length ?? data.count
  }

  mutating func number(_ size: Int = 4) throws -> Int {
    guard position <= end - size, position <= data.count - size else {
      throw DashError.contentMismatch
    }
    var value: UInt64 = 0
    for _ in 0..<size {
      value = value << 8 | UInt64(data[data.startIndex + position])
      position += 1
    }
    guard let int = Int(exactly: value) else { throw DashError.contentMismatch }
    return int
  }

  mutating func signed() throws -> Int {
    Int(Int32(bitPattern: UInt32(try number())))
  }

  mutating func children(allow: Set<String>) throws -> [Box] {
    var boxes: [Box] = []
    while position < end {
      let start = position
      let size32 = try number()
      let fourcc = try number()
      let name = String(decoding: [24,16,8,0].map { UInt8(truncatingIfNeeded: fourcc >> $0) },
                        as: UTF8.self)
      guard allow.contains(name), boxes.count < 10000 else { throw DashError.resource }
      let size = size32 == 1 ? try number(8) : (size32 == 0 ? end - start : size32)
      guard size >= position - start, size <= end - start else { throw DashError.contentMismatch }
      boxes.append(Box(name: name, start: start, payload: position, end: start + size))
      position = start + size
    }
    return boxes
  }
}

struct DashIndex {
  struct Fragment {
    let start: Int
    let length: Int
    let pts: Int
    let dts: Int
    let duration: Int
  }

  let trackID: Int
  let scale: Int
  let fragments: [Fragment]
  let defaultDuration: Int
  let defaultSize: Int
  let defaultFlags: Int
  let isVideo: Bool
  var target: Int { fragments.reduce(1) { max($0, ($1.duration - 1) / scale + 1) } }

  /// Dart inspects the codec configuration and first fragment once. Rebuild
  /// the full byte/time table independently from the original sidx. The first
  /// PTS may differ from the first DTS for a stream with reordered frames.
  init(sidx: Data, start: Int, trackID: Int, scale: Int, pts: Int, dts: Int,
       defaultDuration: Int = 0, defaultSize: Int = 0, defaultFlags: Int = 0,
       isVideo: Bool = false) throws {
    guard start >= 0, trackID > 0, scale > 0, scale <= Int(UInt32.max),
          pts >= 0, dts >= 0, sidx.count <= 1 << 20 else { throw DashError.resource }
    self.trackID = trackID
    self.scale = scale
    self.defaultDuration = defaultDuration
    self.defaultSize = defaultSize
    self.defaultFlags = defaultFlags
    self.isVideo = isVideo
    var top = BoxReader(sidx)
    let indexes = try top.children(allow: ["sidx", "free", "skip"]).filter { $0.name == "sidx" }
    guard indexes.count == 1, let index = indexes.first else { throw DashError.resource }
    var input = BoxReader(sidx, index)
    let version = try input.number()
    guard version == 0 || version == 0x01000000, try input.number() == trackID else {
      throw DashError.contentMismatch
    }
    let units = try input.number()
    func rescale(_ ticks: Int) throws -> Int {
      guard units > 0 else { throw DashError.resource }
      let product = UInt64(ticks).multipliedFullWidth(by: UInt64(scale))
      guard product.high < UInt64(units) else { throw DashError.contentMismatch }
      let (result, remainder) = UInt64(units).dividingFullWidth(product)
      guard remainder == 0, let value = Int(exactly: result) else { throw DashError.contentMismatch }
      return value
    }
    let width = version == 0 ? 4 : 8
    let first = try rescale(input.number(width))
    guard first == pts || first == dts else { throw DashError.contentMismatch }
    var address = try checked(checked(start, plus: index.end), plus: input.number(width))
    _ = try input.number(2)
    let count = try input.number(2)
    guard count > 0, input.end - input.position == count * 12 else { throw DashError.resource }
    var time = 0
    var entries: [Fragment] = []
    entries.reserveCapacity(count)
    for _ in 0..<count {
      let length = try input.number()
      let duration = try rescale(input.number())
      let sap = try input.number()
      guard (1..<0x80000000).contains(length), duration > 0, sap == 0x90000000 ||
          sap == 0xA0000000 || sap == 0xB0000000 else { throw DashError.resource }
      entries.append(Fragment(start: address, length: length, pts: try checked(pts, plus: time),
                              dts: try checked(dts, plus: time), duration: duration))
      address = try checked(address, plus: length)
      time = try checked(time, plus: duration)
    }
    fragments = entries
  }

  func playlist(prefix: String, target: Int) throws -> String {
    var lines = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-TARGETDURATION:\(target)",
                 "#EXT-X-MEDIA-SEQUENCE:0", "#EXT-X-PLAYLIST-TYPE:VOD",
                 "#EXT-X-MAP:URI=\"\(prefix)-init.mp4\""]
    for (i, item) in fragments.enumerated() {
      let seconds = item.duration / scale
      let fraction = ((item.duration % scale) * 1_000_000 + scale / 2) / scale
      guard seconds > 0 || fraction > 0 else { throw DashError.resource }
      lines.append("#EXTINF:\(seconds + fraction / 1_000_000)." +
        String(format: "%06d", fraction % 1_000_000) + ",")
      lines.append("\(prefix)-\(i).m4s")
    }
    return lines.joined(separator: "\n") + "\n#EXT-X-ENDLIST\n"
  }

  /// Match tfhd/tfdt/trun against the actual mdat. This runs once on the
  /// first range read for a fragment, even if AVPlayer requests its tail.
  func validate(_ header: Data, fragment: Fragment) throws {
    var top = BoxReader(header, length: fragment.length)
    let boxes = try top.children(allow: ["moof","mdat","free","skip","styp","emsg","sidx","prft"])
    guard let mdat = boxes.last, mdat.name == "mdat", mdat.payload < mdat.end,
          mdat.payload <= min(header.count, 512 * 1024),
          let moof = boxes.first(where: { $0.name == "moof" }),
          boxes.filter({ $0.name == "moof" || $0.name == "mdat" }).count == 2,
          boxes.allSatisfy({ $0.start < moof.end || ["free","skip","mdat"].contains($0.name) })
    else { throw DashError.contentMismatch }
    var movie = BoxReader(header, moof)
    let children = try movie.children(allow: ["mfhd","traf"])
    guard children.map(\.name) == ["mfhd","traf"] else { throw DashError.resource }
    var mfhd = BoxReader(header, children[0])
    guard try mfhd.number() == 0, try mfhd.number() > 0, mfhd.position == mfhd.end
    else { throw DashError.resource }
    var traf = BoxReader(header, children[1])
    let entries = try traf.children(allow: ["tfhd","tfdt","trun"])
    guard entries.first?.name == "tfhd", let tfdt = entries.first(where: { $0.name == "tfdt" }),
          entries.filter({ $0.name != "trun" }).count == 2, entries.count > 2
    else { throw DashError.resource }

    var tf = BoxReader(header, entries[0])
    let flags = try tf.number()
    guard flags & ~0x02003A == 0, try tf.number() == trackID else { throw DashError.resource }
    if flags & 2 != 0, try tf.number() != 1 { throw DashError.resource }
    let duration = flags & 8 != 0 ? try tf.number() : defaultDuration
    let size = flags & 16 != 0 ? try tf.number() : defaultSize
    let defaults = flags & 32 != 0 ? try tf.number() : defaultFlags
    var decode = BoxReader(header, tfdt)
    let version = try decode.number()
    guard tf.position == tf.end, version == 0 || version == 0x01000000,
          try decode.number(version == 0 ? 4 : 8) == fragment.dts, decode.position == decode.end
    else { throw DashError.mismatch(.timing) }

    var samples = 0
    var offset = mdat.payload
    var dts = fragment.dts
    var first = Int.max
    var end = 0
    var minDuration = Int.max
    var maxDuration = 0
    for box in entries where box.name == "trun" {
      var trun = BoxReader(header, box)
      let flags = try trun.number()
      let count = try trun.number()
      guard flags & ~0x01000F05 == 0, count > 0, samples + count <= 100_000 else {
        throw DashError.resource
      }
      if flags & 1 != 0 {
        guard try checked(moof.start, plus: trun.signed()) == offset else {
          throw DashError.contentMismatch
        }
      } else if samples == 0 { throw DashError.contentMismatch }
      let firstFlags = flags & 4 != 0 ? try trun.number() : defaults
      for i in 0..<count {
        if i & 0x3ff == 0, Task.isCancelled { throw DashError.cancelled }
        let delta = flags & 256 != 0 ? try trun.number() : duration
        let bytes = flags & 512 != 0 ? try trun.number() : size
        let sampleFlags = flags & 1024 != 0 ? try trun.number() : (i == 0 ? firstFlags : defaults)
        let cto = flags & 2048 == 0 ? 0 : (flags >> 24 == 0 ? try trun.number() : try trun.signed())
        guard delta > 0, bytes > 0, bytes <= mdat.end - offset else { throw DashError.resource }
        minDuration = min(minDuration, delta)
        maxDuration = max(maxDuration, delta)
        if samples == 0, sampleFlags & 0x10000 != 0 || (sampleFlags >> 24) & 3 == 1 {
          throw DashError.contentMismatch
        }
        let pts = try checked(dts, plus: cto)
        first = min(first, pts)
        end = max(end, try checked(pts, plus: delta))
        offset += bytes
        dts = try checked(dts, plus: delta)
        samples += 1
      }
      guard trun.position == trun.end else { throw DashError.resource }
    }
    // Keep in sync with fmp4_segment.dart. Only reordered variable-duration
    // video may round presentation boundaries. Never accumulate PTS error.
    guard samples > 0, offset == mdat.end else { throw DashError.contentMismatch }
    let rounding = isVideo && fragment.pts > fragment.dts ? min(maxDuration - minDuration, scale / 1000) : 0
    let expectedEnd = try checked(fragment.pts, plus: fragment.duration)
    // sidx can describe the final presentation interval rather than the
    // decode span. Keep every tfdt and every interior boundary anchored.
    let decoded = dts - fragment.dts
    if decoded != fragment.duration {
      guard fragment.start == fragments.last?.start,
            first == fragment.pts, end == expectedEnd,
            abs(decoded - fragment.duration) <= rounding
      else { throw DashError.mismatch(.timing) }
    }
    guard abs(first - fragment.pts) <= (fragment.start == fragments.first?.start ? 0 : rounding),
          abs(end - expectedEnd) <= rounding
    else { throw DashError.mismatch(.timing) }
  }
}
