import Foundation

/// Stored by the playback session, never by a particular platform view.
/// A newly mounted HUD may not see another subtitle or rate event for minutes.
struct MpvOverlayState {
  private(set) var source = 0
  private(set) var seek = 0
  private(set) var media: Double?
  private(set) var embedded = ""
  private var primary = ""
  private var secondary = ""
  private var playing = false
  private var seeking = false
  private var waiting = false
  private var idle = false
  private var speed = 1.0

  var rate: Double { playing && !seeking && !waiting && !idle ? speed : 0 }

  mutating func merge(_ event: [String: Any]) -> Bool {
    guard let next = event["source"] as? Int, next > 0, next >= source,
          let properties = event["properties"] as? [String: String] else { return false }
    if next > source {
      self = MpvOverlayState()
      source = next
    }
    if let serial = event["seek"] as? Int {
      guard serial >= seek else { return false }
      seek = serial
    }
    if let value = properties["time-pos"], let time = Double(value), time.isFinite, time >= 0 {
      media = time
    }
    if let value = properties["speed"], let x = Double(value), x.isFinite, x > 0 { speed = x }
    if let value = properties["playing"] { playing = value == "yes" }
    if let value = properties["seeking"] { seeking = value == "yes" }
    if let value = properties["paused-for-cache"] { waiting = value == "yes" }
    if let value = properties["core-idle"] { idle = value == "yes" }
    if properties["sub-text"] != nil || properties["secondary-sub-text"] != nil {
      if let value = properties["sub-text"] { primary = value }
      if let value = properties["secondary-sub-text"] { secondary = value }
      embedded = [primary, secondary].filter { !$0.isEmpty }.joined(separator: "\n")
    }
    return true
  }
}
