import Foundation

/// AVPlayer can retain disjoint ranges across seeks. A progress bar can only
/// represent the contiguous buffer at the playhead, not a later island.
struct PlaybackBuffer {
  private var last: Int?

  mutating func update(at position: Double, ranges: [(Double, Double)]) -> Int? {
    guard position.isFinite, position >= 0 else { return nil }
    var end = position
    // Ranges may arrive out of order after a seek.
    let valid = ranges.filter { $0.0.isFinite && $0.1.isFinite && $0.0 <= $0.1 }
    let ordered = valid.count > 1 ? valid.sorted { $0.0 < $1.0 } : valid
    for (start, stop) in ordered {
      guard start <= end + 0.001 else { break }
      end = max(end, stop)
    }
    guard end * 1000 < Double(Int.max) else { return nil }
    let ms = Int(end * 1000)
    guard ms != last else { return nil }
    last = ms
    return ms
  }
}
