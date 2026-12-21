import Foundation

/// Only the most recent request may complete. A seek has a bounded sample
/// history per opened item. Times never include wall-clock dates or URLs.
struct PlayerTiming {
  private var pending: (id: Int, start: UInt64)?
  private(set) var completed = 0
  private(set) var samples = [Int]()

  mutating func begin(_ id: Int, now: UInt64 = DispatchTime.now().uptimeNanoseconds) {
    pending = (id, now)
  }

  mutating func finish(_ id: Int, success: Bool, now: UInt64 = DispatchTime.now().uptimeNanoseconds) {
    guard let active = pending, id == active.id else { return }
    pending = nil
    guard success, now >= active.start else { return }
    completed += 1
    if samples.count == 60 { samples.removeFirst() }
    samples.append(Int((now - active.start) / 1_000_000))
  }

  var values: [String: Any] {
    ["seekMs": samples, "seekCount": completed]
  }
}
