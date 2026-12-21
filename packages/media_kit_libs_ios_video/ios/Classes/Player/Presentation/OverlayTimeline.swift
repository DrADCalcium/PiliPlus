import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Media time is expressed in seconds here. Conversion from the wire's
/// milliseconds happens once at the boundary, before applying playback rate.
struct OverlayTime {
  private(set) var origin = 0.0
  private(set) var host = 0.0
  private(set) var rate = 0.0
  private(set) var initialized = false

  func at(_ now: Double) -> Double { origin + max(0, now - host) * rate }

  @discardableResult
  mutating func sync(media: Double, host now: Double, rate speed: Double, force: Bool = false) -> Bool {
    guard media.isFinite, media >= 0, now.isFinite, speed.isFinite, speed >= 0 else { return false }
    // Don't restart animations on every sample. Always adopt seeks and
    // transitions to/from a still image, including tiny backward steps.
    if !force && initialized && rate == speed &&
        (speed > 0 ? abs(media - at(now)) < 0.040 : media == origin) { return false }
    initialized = true
    origin = media
    host = now
    rate = speed
    return true
  }
}

struct SubtitleTimeline {
  struct Cue: Equatable {
    let from: Double
    let to: Double
    let text: String
  }
  private(set) var cues: [Cue] = []
  var delay = 0.0

  init(_ entries: [[Any]] = []) {
    // Dart supplies the already merged, nonoverlapping subtitle segments.
    for row in entries {
      guard row.count == 3, let begin = row[0] as? NSNumber, let end = row[1] as? NSNumber,
            let text = row[2] as? String else { continue }
      let from = begin.doubleValue / 1e6, to = end.doubleValue / 1e6
      guard from >= (cues.last?.to ?? 0), to > from, to.isFinite else { continue }
      cues.append(Cue(from: from, to: to, text: text))
    }
  }

  func lookup(_ media: Double) -> (text: String?, next: Double?) {
    let pos = media - delay
    var low = 0, high = cues.count
    while low < high {
      let mid = (low + high) / 2
      if cues[mid].to <= pos { low = mid + 1 } else { high = mid }
    }
    guard low < cues.count else { return (nil, nil) }
    let cue = cues[low]
    if pos < cue.from { return (nil, cue.from + delay) }
    return (cue.text, cue.to + delay)
  }
}

struct DanmakuStyle: Equatable {
  let font: Double
  let weight: Int
  let stroke: Double
  let area: Double
  let line: Double
  let duration: Double
  let still: Double
  let fixed: Bool
  let massive: Bool
  let fallback: Bool
  let safe: Bool
  let hidden: Set<String>

  init(_ args: [String: Any] = [:]) {
    func number(_ key: String, _ normal: Double, _ range: ClosedRange<Double>) -> Double {
      guard let value = (args[key] as? NSNumber)?.doubleValue, value.isFinite else { return normal }
      return min(range.upperBound, max(value, range.lowerBound))
    }
    font = number("font", 15, 1...256)
    weight = Int(number("weight", 3, 0...8))
    stroke = number("stroke", 1, 0...32)
    area = number("area", 1, 0...1)
    line = font * number("line", 1.6, 0.2...10)
    duration = number("duration", 8, 0.05...600)
    still = number("still", 4, 0.05...600)
    fixed = args["fixed"] as? Bool == true
    massive = args["massive"] as? Bool == true
    fallback = args["fallback"] as? Bool == true
    safe = args["safe"] as? Bool != false
    hidden = Set(args["hide"] as? [String] ?? [])
  }

  func lanes(height: Double) -> Int {
    max(0, Int(max(0, height - 4) * area / line) - (safe && area == 1 ? 1 : 0))
  }
}

struct OverlayMessage {
  let id: Int
  let time: Double
  let text: String
  let type: String
  let color: UInt32
  let count: Int?
  let own: Bool
  let vip: Bool
  let motion: [String: Any]?

  init?(_ raw: [String: Any], liveTime: Double? = nil) {
    guard let id = raw["id"] as? Int, let text = raw["text"] as? String, !text.isEmpty,
          let type = raw["type"] as? String, ["scroll", "bottom", "top", "special"].contains(type),
          let time = liveTime ?? (raw["at"] as? NSNumber).map({ $0.doubleValue / 1000 }),
          time.isFinite, time >= 0 else { return nil }
    self.id = id
    self.text = text
    self.type = type
    self.time = time
    color = (raw["color"] as? NSNumber)?.uint32Value ?? 0xffffffff
    count = raw["count"] as? Int
    own = raw["own"] as? Bool == true
    vip = raw["vip"] as? Bool == true
    motion = raw["motion"] as? [String: Any]
    if type == "special", motion == nil { return nil }
  }
}

/// Small sorted lookahead window. An overlapping batch may be delivered
/// twice after a data refresh. A new epoch deliberately permits a replay.
struct OverlayQueue {
  private(set) var epoch = -1
  private var items: [OverlayMessage] = []
  private var index = 0
  private var times: [Int: Double] = [:]
  private var nextPurge = 0.0
  var next: Double? { index < items.count ? items[index].time : nil }

  mutating func reset(_ value: Int) {
    guard value >= epoch else { return }
    epoch = value
    items.removeAll(keepingCapacity: true)
    times.removeAll(keepingCapacity: true)
    nextPurge = 0
    index = 0
  }

  @discardableResult
  mutating func enqueue(_ batch: [OverlayMessage], epoch: Int, now: Double) -> Int {
    guard self.epoch == epoch else { return 0 }
    if index > 0 && (index >= 256 || index == items.count) {
      items.removeFirst(index)
      index = 0
    }
    if times.count > 1024 && now >= nextPurge {
      times = times.filter { $0.value >= now - 30 }
      nextPurge = now + 5
    }
    func earlier(_ left: OverlayMessage, _ right: OverlayMessage) -> Bool {
      left.time == right.time ? left.id < right.id : left.time < right.time
    }
    var inserted = 0
    var outOfOrder = false
    for item in batch where item.time >= now - 2 && times[item.id] == nil {
      if let tail = items.last, earlier(item, tail) { outOfOrder = true }
      items.append(item)
      times[item.id] = item.time
      inserted += 1
    }
    // The normal five-second window arrives in time order. A late segment
    // may overlap that window, but must never resurrect an already popped row.
    if outOfOrder {
      if index > 0 { items.removeFirst(index); index = 0 }
      items.sort(by: earlier)
    }
    return inserted
  }

  mutating func pop(until time: Double) -> OverlayMessage? {
    guard index < items.count, items[index].time <= time else { return nil }
    defer { index += 1 }
    return items[index]
  }
}

/// Scroll and fixed messages have independent occupancy, matching canvas_danmaku.
struct DanmakuTracks {
  struct Frame {
    let id: Int
    let lane: Int
    let scrolling: Bool
    let width: Double
    var start: Double
    let duration: Double
    let speed: Double
    var end: Double { start + duration }
    func x(at time: Double, width view: Double) -> Double {
      scrolling ? view - max(0, time - start) * speed : (view - width) / 2
    }
  }

  private var scroll = [Int: Frame]()
  private var fixed = [Int: Frame]()
  private var suspended: Int?
  private var denseLane = 0

  mutating func suspend(_ id: Int?) { suspended = id }

  mutating func resume(_ frame: Frame) {
    suspended = nil
    if frame.scrolling {
      if scroll[frame.lane]?.id == frame.id { scroll[frame.lane] = frame }
    } else if fixed[frame.lane]?.id == frame.id { fixed[frame.lane] = frame }
  }

  // Defer measuring/rasterizing until a lane could actually admit the text.
  // The same width is reused if several scrolling tails must be compared.
  mutating func place(_ message: OverlayMessage, at time: Double, width measure: @autoclosure () -> Double,
                      size: CGSize, style: DanmakuStyle) -> Frame? {
    let type = message.type
    let view = Double(size.width), lanes = style.lanes(height: Double(size.height))
    guard !style.hidden.contains(type), view > 0 else { return nil }
    var measured: Double?
    func widthOnce() -> Double {
      if let measured { return measured }
      let value = measure()
      measured = value
      return value
    }
    if type == "special" {
      let ms = (message.motion?["duration"] as? NSNumber)?.doubleValue ?? 0
      guard ms.isFinite, ms > 0 else { return nil }
      let width = widthOnce()
      guard width.isFinite, width > 0 else { return nil }
      return Frame(id: message.id, lane: -1, scrolling: false, width: width,
                   start: time, duration: ms / 1000, speed: 0)
    }
    guard lanes > 0 else { return nil }
    if type != "scroll" {
      for index in 0..<lanes {
        let lane = type == "bottom" ? lanes - 1 - index : index
        if let last = fixed[lane], last.end > time || last.id == suspended { continue }
        let width = widthOnce()
        guard width.isFinite, width > 0 else { return nil }
        let frame = Frame(id: message.id, lane: lane, scrolling: false, width: width,
                          start: time, duration: style.still, speed: 0)
        fixed[lane] = frame
        return frame
      }
      if !style.fallback || style.hidden.contains("scroll") { return nil }
    }
    func velocity() -> Double { (view + (style.fixed ? 0 : widthOnce())) / style.duration }
    func canEnter(_ lane: Int) -> Bool {
      guard let old = scroll[lane] else { return true }
      if old.id == suspended { return false }
      let right = old.x(at: time, width: view) + old.width
      // The previous tail must enter the viewport before this head,
      // and leave it before this head reaches the opposite edge.
      return right <= view && (style.fixed || old.end <= time + view / velocity())
    }
    let free = (0..<lanes).first(where: canEnter)
    guard free != nil || style.massive else { return nil }
    let width = widthOnce()
    guard width.isFinite, width > 0 else { return nil }
    let speed = velocity()
    let lane = free ?? (denseLane % lanes)
    if free == nil { denseLane = (lane + 1) % lanes }
    let frame = Frame(id: message.id, lane: lane, scrolling: true, width: width,
                      start: time, duration: (view + width) / speed, speed: speed)
    scroll[lane] = frame
    return frame
  }
}
