import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main
struct PlayerTests {
  static func main() async throws {
    try testWire()
    try testDashIndex()
    try testReorderedVideo()
    try await testPortraitTail()
    try await testTransport()
    try await testLease()
    testGeometry()
    testOverlay()
    testControls()
    testPopupLayout()
    testTiming()
    testBuffer()
    testOverlayRestore()
    print("Native player tests passed")
  }

  static func testPopupLayout() {
    // Material PopupMenuButton with six 35 pt items and 8 pt vertical padding.
    let content = CGSize(width: 88, height: 226)
    let landscape = PlayerPopupLayout(safe: CGRect(x: 0, y: 0, width: 852, height: 393), centerX: 426,
                                      anchor: CGRect(x: 700, y: 346, width: 42, height: 34), content: content)
    let left = PlayerPopupLayout(safe: CGRect(x: 0, y: 0, width: 393, height: 852), centerX: 196.5,
                                 anchor: CGRect(x: 10, y: 786, width: 42, height: 34), content: content)
    let short = PlayerPopupLayout(safe: CGRect(x: 20, y: 0, width: 280, height: 192), centerX: 160,
                                  anchor: CGRect(x: 272, y: 147, width: 42, height: 34), content: content)
    let enter = PlayerTransition(from: 0, to: 1, now: 0, fullDuration: PlayerMotion.popup)
    let leave = PlayerTransition(from: 1, to: 0, now: 0, fullDuration: PlayerMotion.popup)
    let cancel = PlayerTransition(from: 0.4, to: 0, now: 0, fullDuration: PlayerMotion.popup)
    func sample(_ transition: PlayerTransition, _ ms: Double) -> PlayerPopupFrame {
      PlayerPopupFrame(progress: transition.popupProgress(at: ms / 1000), rows: 6)
    }
    let first = sample(enter, 20)
    let a = landscape.surface(first), b = left.surface(first)
    precondition(abs(a.minX - 686) < 0.001 && a.minY == 346 && abs(a.width - 56) < 0.001)
    precondition(b.minX == 10 && abs(left.contentFrame(in: b).minX + 46) < 0.001)
    let early = landscape.surface(sample(enter, 50))
    precondition(abs(early.minY - 337.91666667) < 0.001 && early.maxY == 385)
    let full = landscape.surface(sample(enter, 300))
    precondition(full == CGRect(x: 630, y: 159, width: 112, height: 226))
    precondition(landscape.surface(sample(leave, 125)) == full)
    precondition(abs(landscape.surface(sample(leave, 200)).minY - 243.75) < 0.001)
    precondition(abs(sample(cancel, 60).progress - 0.2) < 0.001)
    precondition(short.surface(sample(enter, 300)) == CGRect(x: 180, y: 8, width: 112, height: 176))
    precondition(short.scrollOffset(rowTop: 43) == 43 && short.scrollOffset(rowTop: 183) == 50)
    let touch = PlayerPopupLayout(safe: landscape.safe, centerX: 426,
                                  anchor: CGRect(x: 520, y: 52, width: 0, height: 0), content: content)
    precondition(touch.surface(sample(enter, 100)).minX == 520)
    // Reconstruct CA's piecewise interpolation between the actual keys,
    // including the change from growing down to sliding up at the edge.
    for transition in [enter, leave, cancel] {
      for layout in [landscape, left, short] {
        let keys = layout.keyTimes(transition, rows: 6, visible: Array(0..<6))
        precondition(keys.first == 0 && keys.last == 1 && keys.count < 24)
        func components(_ time: Double) -> [Double] {
          let frame = sample(transition, time * transition.duration * 1000)
          let rect = layout.surface(frame)
          let content = layout.contentFrame(in: rect)
          precondition(content.size == layout.size && abs(content.maxX - rect.maxX) < 0.001)
          let surface: [Double] = [Double(content.midX), Double(content.midY), Double(rect.width),
                                   Double(rect.height), frame.opacity]
          return surface + (0..<6).map { frame.opacity(row: $0) }
        }
        for (a, b) in zip(keys, keys.dropFirst()) {
          let low = components(a), high = components(b)
          for fraction in [0.1, 0.5, 0.9] {
            let actual = components(a + fraction * (b - a))
            for i in low.indices {
              precondition(abs(low[i] + fraction * (high[i] - low[i]) - actual[i]) < 0.0001)
            }
          }
        }
      }
    }
  }

  static func testOverlayRestore() {
    var state = MpvOverlayState()
    func event(_ fields: [String: String], _ source: Int = 1, _ seek: Int = 2) -> [String: Any] {
      ["properties": fields, "source": source, "seek": seek]
    }
    precondition(state.merge(event(["time-pos": "7.5", "speed": "1.5", "playing": "yes",
                                    "paused-for-cache": "yes", "sub-text": "中",
                                    "secondary-sub-text": "en"])))
    precondition(state.media == 7.5 && state.rate == 0 && state.embedded == "中\nen")
    precondition(state.merge(event(["paused-for-cache": "no"])))
    precondition(state.rate == 1.5 && state.embedded == "中\nen")
    precondition(!state.merge(event(["time-pos": "4"], 1, 1)))
    precondition(state.media == 7.5)
    precondition(state.merge(event(["seeking": "yes", "sub-text": ""], 1, 3)))
    precondition(state.rate == 0 && state.embedded == "en")
    precondition(state.merge(event(["seeking": "no", "core-idle": "yes"], 1, 3)))
    precondition(state.rate == 0)
    precondition(state.merge(event(["core-idle": "no", "time-pos": "nan"], 1, 3)))
    precondition(state.rate == 1.5 && state.media == 7.5)
    precondition(state.merge(event(["playing": "yes", "time-pos": "0"], 2, 0)))
    precondition(state.embedded.isEmpty && state.rate == 1 && state.media == 0)
    precondition(!state.merge(event(["sub-text": "old"], 1, 4)))
  }

  static func testBuffer() {
    var buffer = PlaybackBuffer()
    let spans: [(Double, Double)] = [(60, 65), (0, 12), (70, 81), (64, 68), (68.0005, 69)]
    precondition(buffer.update(at: 1, ranges: spans) == 12000)
    precondition(buffer.update(at: 2.5, ranges: spans) == nil)
    precondition(buffer.update(at: 62, ranges: spans) == 69000)
    precondition(buffer.update(at: 32, ranges: spans) == 32000)
    precondition(buffer.update(at: 79, ranges: spans) == 81000)
    precondition(buffer.update(at: 9, ranges: spans) == 12000)
    precondition(buffer.update(at: 9, ranges: []) == 9000)
    precondition(buffer.update(at: .nan, ranges: spans) == nil)
    precondition(buffer.update(at: 12, ranges: [(4, .infinity), (5, 2)]) == 12000)
  }

  static func testTiming() {
    var timing = PlayerTiming()
    timing.begin(1, now: 0)
    timing.begin(2, now: 3_000_000)
    timing.finish(1, success: true, now: 9_000_000)
    timing.finish(2, success: true, now: 10_000_000)
    timing.finish(2, success: true)
    timing.begin(3)
    timing.finish(3, success: false)
    precondition(timing.samples == [7] && timing.completed == 1)
    for n in 4...80 {
      timing.begin(n, now: 0)
      timing.finish(n, success: true, now: UInt64(n) * 1_000_000)
    }
    precondition(timing.samples == Array(21...80) && timing.completed == 78)
  }

  static func testControls() {
    let show = PlayerTransition(from: 0, to: 1, now: 0, fullDuration: PlayerMotion.bars)
    let hide = PlayerTransition(from: show.progress(at: 0.036), to: 0, now: 0.036,
                                fullDuration: PlayerMotion.bars)
    precondition(abs(hide.duration - 0.036) < 0.00001)
    precondition(abs(hide.progress(at: 0.054) - 0.18) < 0.00001)
    precondition(hide.progress(at: 0.073) == 0)
    // The subtitle moves independently of bar and video transforms.
    let original = PlayerCaptionInset(20, replacing: nil, now: 0)
    precondition(original.offset(at: 0) == 0)
    let lifted = PlayerCaptionInset(70, replacing: original, now: 0)
    precondition(abs(lifted.offset(at: 0.04) - 30) < 0.0001)
    let lowered = PlayerCaptionInset(20, replacing: lifted, now: 0.04)
    precondition(abs(lowered.offset(at: 0.04) + 20) < 0.0001)
    precondition(abs(lowered.offset(at: 0.09) + 10) < 0.0001)
    precondition(lowered.offset(at: 0.15) == 0)
    let dragged = PlayerCaptionInset(130, replacing: lowered, now: 0.09)
    precondition(abs(dragged.initialOffset - 100) < 0.0001)
    // Reference values measured with MaterialApp + PlayerBar and MarqueeText.
    for (factor, vod, live) in [(1.0, 63, 63), (1.25, 73, 71), (1.5, 82, 80)] {
      let scale = CGFloat(factor)
      let main = PlayerTitleMetrics(live: false, titleSize: 16 * scale, detailSize: 11 * scale)
      let room = PlayerTitleMetrics(live: true, titleSize: 15 * scale, detailSize: 12 * scale)
      precondition(24 + main.title + main.gap + main.detail == CGFloat(vod))
      precondition(26 + room.title + room.gap + room.detail == CGFloat(live))
    }
    let tooltipWindow = CGSize(width: 390, height: 844)
    let tooltipSize = CGSize(width: 74, height: 32)
    precondition(PlayerBarGeometry.tooltipOrigin(in: tooltipWindow, size: tooltipSize,
      anchor: CGPoint(x: 21, y: 29)) == CGPoint(x: 10, y: 53))
    precondition(PlayerBarGeometry.tooltipOrigin(in: tooltipWindow, size: tooltipSize,
      anchor: CGPoint(x: 369, y: 816)) == CGPoint(x: 306, y: 760))
    precondition(PlayerBarGeometry.tooltipOrigin(in: tooltipWindow, size: tooltipSize,
      anchor: CGPoint(x: 195, y: 227)) == CGPoint(x: 158, y: 251))
    let area = PlayerSliderScale(minimum: 0.1, maximum: 1, step: 0.1, discrete: true)
    precondition(area.tickCount(width: 137) == 0 && area.tickCount(width: 138) == 10)
    precondition(abs(area.snapped(0.32) - 0.3) < 0.0001 && area.snapped(-1) == 0.1)
    let delay = PlayerSliderScale(minimum: -5, maximum: 5, step: 0.05, discrete: true)
    precondition(delay.tickCount(width: 280) == 0 && delay.fraction(0) == 0.5)
    precondition(abs(delay.snapped(-0.37) + 0.35) < 0.00001 && delay.snapped(5.04) == 5)
    let line = PlayerSliderScale(minimum: 1, maximum: 3, step: 0.1, discrete: false)
    precondition(line.tickCount(width: 440) == 0)
    let iconReverse = PlayerTransition(from: 0.57, to: 0, now: 0, fullDuration: PlayerMotion.playPause)
    let frames = iconReverse.iconFrames
    precondition(frames.count == 10 && frames.first == 0.57 && frames.last == 0)
    precondition(abs(iconReverse.duration - 0.114) < 0.00001)
    precondition(PlayerPlayPause.paths.count == 3 && show.iconFrames.count == 16)
    for track in PlayerPlayPause.paths {
      precondition(track.indices.count == 13 && track.frames.count == 16)
      for t in frames {
        let sample = track.sample(t)
        precondition(track.indices.allSatisfy { $0 + 1 < sample.points.count })
        precondition(sample.points.allSatisfy { $0.isFinite && (0...48).contains($0) })
      }
    }
    let upper = PlayerPlayPause.paths[0]
    precondition(upper.sample(0).points[0] == 16.046875 && upper.sample(1).points[0] == 36)
    precondition(abs(PlayerPlayPause.paths[2].sample(0.3).opacity - 0.366666667) < 0.00001)
    precondition(abs(PlayerMotion.easeInOut(0.25) - 0.12916) < 0.0001)
    precondition(abs(PlayerMotion.easeInOut(0.75) - 0.87084) < 0.0001)
    let size = CGSize(width: 400, height: 240)
    let p = PlayerGesture(size: size, config: ["quick":true, "levels":true, "slideFS":true])
    precondition(p.doubleTap(99.9) == .left && p.doubleTap(100) == .center)
    precondition(p.doubleTap(299) == .center && p.doubleTap(300) == .right)
    precondition(PlayerGesture(size: size, config: [:]).doubleTap(0) == .center)
    let center = CGPoint(x: 200, y: 120)
    precondition(p.direction(from: center, to: CGPoint(x: 230, y: 130)) == nil)
    precondition(p.direction(from: center, to: CGPoint(x: 231, y: 130)) == .horizontal)
    precondition(p.direction(from: center, to: CGPoint(x: 200, y: 150)) == .fullScreen)
    precondition(p.direction(from: CGPoint(x: 40, y: 120), to: CGPoint(x: 40, y: 100)) == .brightness)
    precondition(p.direction(from: CGPoint(x: 360, y: 120), to: CGPoint(x: 360, y: 150)) == .volume)
    precondition(!p.supportsPan(at: CGPoint(x: 24.9, y: 100)) && p.supportsPan(at: CGPoint(x: 25, y: 100)))
    precondition(p.requestedScreen(dy: -3, current: false) == true)
    let reverse = PlayerGesture(size: size, config: ["slideFS":true,"reverse":true])
    precondition(reverse.requestedScreen(dy: -3, current: true) == false)
    precondition(reverse.requestedScreen(dy: -2.5, current: true) == nil)
    precondition(p.isCancel(CGPoint(x: 50,y: 30)) && p.isCancel(CGPoint(x: 350,y: 30)))
    precondition(!p.isCancel(CGPoint(x: 51, y: 30)) && !p.isCancel(CGPoint(x: 30, y: 31)))
    precondition(p.drag(origin: 10000, distance: 10, scale: 60000, total: 30000) == 11500)
    precondition(p.drag(origin: 10000, distance: -100, scale: 60000, total: 30000) == 0)
    precondition(p.drag(origin: 10000, distance: 300, scale: 60000, total: 30000) == 30000)
    for mode in ["live", "lock"] {
      let g = PlayerGesture(size: size, config: [mode:true, "quick":true])
      precondition(g.doubleTap(0) == nil && g.direction(from: center, to: CGPoint(x: 300,y: 120)) == nil)
    }
    for (name, embedded, full) in [("alwaysShow",true,true),("alwaysHide",false,false),
                                  ("onlyShowFullScreen",false,true),("onlyHideFullScreen",true,false)] {
      for isFull in [false,true] {
        for seeking in [false,true] {
          let visible = PlayerBarGeometry.thinBar(name, full:isFull, controls:false, seeking:seeking, live:false)
          precondition(visible == (seeking || (isFull ? full : embedded)))
          precondition(!PlayerBarGeometry.thinBar(name, full:isFull, controls:true, seeking:seeking, live:false))
          precondition(!PlayerBarGeometry.thinBar(name, full:isFull, controls:false, seeking:seeking, live:true))
        }
      }
    }
    precondition(PlayerBarGeometry.bottomHeight(live: false, chapters: false, trend: false) == 79)
    precondition(PlayerBarGeometry.bottomHeight(live: false, chapters: true, trend: false) == 88.75)
    precondition(PlayerBarGeometry.bottomHeight(live: false, chapters: true, trend: true) == 100.75)
    precondition(PlayerBarGeometry.bottomHeight(live: true, chapters: true, trend: true) == 60)
    for position in [0.0, 0.2, 0.4, 0.5, 0.8, 1.0] {
      let t = PlayerMotion.inverseEaseInOut(position)
      precondition(abs(PlayerMotion.easeInOut(t) - position) < 0.0001)
    }
    let popup = PlayerPopupFrame(progress: 0.2, rows: 6)
    precondition(popup.width == 1 && abs(popup.height - 0.25) < 0.0001)
    precondition(abs(popup.opacity - 0.6) < 0.0001 && popup.opacity(row: 2) == 0)
    precondition(popup.opacity(row: 0) > 0 && popup.opacity(row: 0) < 1)
    precondition(PlayerPopupFrame(progress: 1, rows: 6).opacity(row: 5) == 1)
    let aTab = CGRect(x: 20, y: 45, width: 32, height: 3)
    let bTab = CGRect(x: 116, y: 45, width: 64, height: 3)
    for ratio in stride(from: CGFloat(0), through: 1, by: 0.05) {
      let forward = PlayerMotion.tabIndicator(aTab, bTab, ratio)
      let reverse = PlayerMotion.tabIndicator(bTab, aTab, 1 - ratio)
      precondition(abs(forward.minX - reverse.minX) < 0.001 && abs(forward.maxX - reverse.maxX) < 0.001)
      precondition(forward.minX >= 19.999 && forward.maxX <= 180.001 && forward.height == 3)
    }
    precondition(PlayerMotion.tabIndicator(aTab, bTab, 0.5).width > bTab.width)
    let tangent = PlayerBarGeometry.trendTangent(previous: CGPoint(x: 0, y: 12),
                                                next: CGPoint(x: 40, y: 2))
    precondition(abs(tangent.x - 7) < 0.0001 && abs(tangent.y + 1.75) < 0.0001)
    let tail = PlayerBarGeometry.trendTangent(previous: CGPoint(x: 20, y: 12),
                                             next: CGPoint(x: 40, y: 12))
    precondition(abs(tail.x - 3.5) < 0.0001 && tail.y == 0)
    let small = PlayerBarGeometry(available: 400, leading: 190, trailing: 310, titled: false)
    precondition(small.scale == 0.8 && small.right == 152)
    let wide = PlayerBarGeometry(available: 700, leading: 160, trailing: 200, titled: true)
    precondition(wide.title == 340 && wide.right == 500)
    for w in [CGFloat(0), 240, 320, 375, 499, 500, 501, 768, 1024] {
      for title in [true, false] {
        let bar = PlayerBarGeometry(available: w, leading: 84, trailing: 336, titled: title)
        precondition(bar.right + 0.001 >= 84 * bar.scale)
        precondition(bar.right + 336 * bar.scale <= w + 0.001)
        precondition(bar.title == (title ? max(0, w - 420) : 0))
      }
    }
    for x in [CGFloat(4), 150, 399] {
      let a = PlayerGesture.bubble(point: CGPoint(x: x, y: 220), item: CGRect(x: 0, y: 210, width: 400, height: 20),
                                   width: 400, height: 240, count: 4)
      precondition(a.frame.minX >= 8 && a.frame.maxX <= 392 && a.above && a.arrowX <= 154 && a.arrowX >= 6)
    }
  }

  static func testOverlay() {
    var time = OverlayTime()
    precondition(time.sync(media: 2, host: 12, rate: 1.5))
    precondition(time.at(14) == 5)
    precondition(!time.sync(media: 5.02, host: 14, rate: 1.5))
    precondition(time.sync(media: 5, host: 14, rate: 0))
    precondition(time.at(500) == 5)
    precondition(time.sync(media: 2, host: 500, rate: 2))
    precondition(time.at(501) == 4 && !time.sync(media: .nan, host: 502, rate: 1))
    var cues = SubtitleTimeline([[0, 500000, "甲"], [500000, 1000000, "乙"],
                                 [1400000, 2000000, "下一行"], [1, 2, "invalid"]])
    precondition(cues.cues.count == 3 && cues.lookup(0.5).text == "乙")
    cues.delay = 0.25
    precondition(cues.lookup(0).next == 0.25 && cues.lookup(0.5).text == "甲")
    precondition(cues.lookup(1.25).text == nil && cues.lookup(1.25).next == 1.65)
    cues.delay = -1
    precondition(cues.lookup(0.5).text == "下一行" && cues.lookup(1).text == nil)
    func dm(_ id: Int, _ kind: String = "scroll") -> OverlayMessage {
      OverlayMessage(["id":id, "at": id * 100, "text":"弹幕", "type":kind])!
    }
    var queue = OverlayQueue()
    queue.reset(1)
    precondition(queue.enqueue([dm(2), dm(1), dm(2)], epoch: 1, now: 0) == 2)
    precondition(queue.pop(until: 0.1)?.id == 1 && queue.next == 0.2)
    precondition(queue.enqueue([dm(1),dm(3)], epoch: 1, now: 0.15) == 1)
    precondition(queue.pop(until: 1)?.id == 2 && queue.pop(until: 1)?.id == 3 && queue.next == nil)
    queue.reset(2)
    precondition(queue.enqueue([dm(1)], epoch: 1, now: 0) == 0)
    precondition(queue.enqueue([dm(1)], epoch: 2, now: 0) == 1)
    queue.reset(3)
    precondition(queue.enqueue([dm(1), dm(4), dm(5)], epoch: 3, now: 0) == 3)
    precondition(queue.pop(until: 0.2)?.id == 1)
    precondition(queue.enqueue([dm(3), dm(1), dm(2), dm(6)], epoch: 3, now: 0.15) == 3)
    for id in 2...6 { precondition(queue.pop(until: 1)?.id == id) }
    precondition(queue.next == nil)
    var slots = DanmakuTracks()
    let size = CGSize(width: 320, height: 52)
    let style = DanmakuStyle()
    precondition(style.lanes(height: 52) == 1 && style.lanes(height: 10) == 0)
    let a = slots.place(dm(1), at: 0, width: 80, size: size, style: style)!
    precondition(a.x(at: 2, width: 320) == 220 && a.end == 8)
    precondition(slots.place(dm(2), at: 2, width: 240, size: size, style: style) == nil)
    precondition(slots.place(dm(3), at: 2, width: 80, size: size, style: style) != nil)
    precondition(slots.place(dm(4, "top"), at: 2, width: 80, size: size, style: style)?.lane == 0)
    precondition(slots.place(dm(5, "bottom"), at: 2, width: 80, size: size, style: style) == nil)
    let alt = DanmakuStyle(["fallback":true, "massive":true, "fixed":true])
    let dense = slots.place(dm(6, "bottom"), at: 2, width: 80, size: size, style: alt)!
    precondition(dense.scrolling && dense.duration == 10 && dense.speed == 40)
    slots.suspend(6)
    precondition(slots.place(dm(7), at: 15, width: 16, size: size, style: style) == nil)
    slots.resume(dense)
    precondition(slots.place(dm(7), at: 15, width: 16, size: size, style: style) != nil)
    // Eight combinations of fixed speed, dense mode and fallback. Expected
    // admissions are from the original eager-measurement implementation.
    var measures = 0, admitted = 0
    for variant in 0..<8 {
      var tracks = DanmakuTracks()
      let mode = DanmakuStyle(["fixed":variant & 1 != 0, "massive":variant & 2 != 0,
                               "fallback":variant & 4 != 0])
      for id in 1...3000 {
        let type = ["scroll","scroll","scroll","top","bottom","scroll","scroll"][id % 7]
        func measure() -> Double { measures += 1; return Double(15 + id * 73 % 500) }
        if tracks.place(dm(id, type), at: Double(id / 12) / 10, width: measure(),
                        size: CGSize(width: 667, height: 320), style: mode) != nil { admitted += 1 }
      }
    }
    precondition(admitted == 11677 && measures <= 15889)
    print("Danmaku: 24000 inputs, \(admitted) admitted, \(measures) width lookups")
    let hidden = DanmakuStyle(["hide":["scroll", "top"]])
    precondition(slots.place(dm(8, "top"), at: 16, width: 80, size: size, style: hidden) == nil)
  }

  private actor MediaFixture {
    let bytes: Data
    var corruptOnce: Int?
    var downloads = 0
    var renewals = 0

    init(_ data: Data) { bytes = data }

    func corrupt(at offset: Int) { corruptOnce = offset }

    func fetch(_ endpoint: DashEndpoint, _ range: Range<Int>) async throws -> DashReply {
      if endpoint.url.path == "/expired" { throw DashError.upstreamStatus(403) }
      downloads += 1
      try await Task.sleep(nanoseconds: 5_000_000)
      var data = bytes.subdata(in: range)
      if let at = corruptOnce, range.contains(at) {
        corruptOnce = nil
        data[at - range.lowerBound] ^= 1
      }
      return DashReply(data: data, total: bytes.count)
    }

    func refresh() throws -> [DashEndpoint] {
      renewals += 1
      return [try DashEndpoint(address: "https://test.bilivideo.com/current", headers: [:])]
    }
  }

  static func testTransport() async throws {
    let (index, bytes) = try sample("pq")
    let end = index.fragments[0].start
    let middle = bytes.range(of: Data("sidx".utf8))!.lowerBound - 4
    let identity = try DashSourceIdentity(total: bytes.count, initialization: bytes.prefix(middle),
      initOffset: 0, sidx: bytes.subdata(in: middle..<end), indexOffset: middle)
    let fixture = MediaFixture(bytes)
    let source = try DashEndpoint(address: "https://test.bilivideo.com/expired", headers: [:])
    let media = try DashMedia(index: index, identity: identity, endpoints: [source],
      read: { try await fixture.fetch($0, $1) }, renew: { try await fixture.refresh() })
    let server = try DashServer(resources: [
      "master.m3u8": .fixed(Data("#EXTM3U\n".utf8), "application/vnd.apple.mpegurl"),
      "video-1.m4s": .segment(media, 1)
    ]) { error in preconditionFailure("unexpected server failure \(error)") }
    defer { server.cancel(closing: true) }
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    @Sendable func load(_ name: String, _ range: String?, _ method: String = "GET") async throws -> (Int, Data) {
      let url = URL(string: server.manifest)!.deletingLastPathComponent().appendingPathComponent(name)
      var request = URLRequest(url: url, timeoutInterval: 4)
      request.httpMethod = method
      request.setValue(range, forHTTPHeaderField: "Range")
      let (reply, response) = try await session.data(for: request)
      return ((response as! HTTPURLResponse).statusCode, reply)
    }
    let (ok, master) = try await load("master.m3u8", nil)
    precondition(ok == 200 && master == Data("#EXTM3U\n".utf8))
    let head = try await load("video-1.m4s", nil, "HEAD")
    precondition(head.0 == 200 && head.1.isEmpty)
    async let a = load("video-1.m4s", "bytes=1-7")
    async let b = load("video-1.m4s", "bytes=-10")
    let (range, suffix) = try await (a, b)
    let start = index.fragments[1].start
    precondition(range.0 == 206 && range.1 == bytes.subdata(in: (start + 1)..<(start + 8)))
    precondition(suffix.0 == 206 && suffix.1 == bytes.suffix(10))
    let renewals = await fixture.renewals
    let reads = await fixture.downloads
    precondition(renewals == 1 && reads == 2)
    for value in ["bytes=900000-", "bytes=1-0", "bytes=0-1,3-5", "bytes=-0"] {
      let bad = try await load("video-1.m4s", value)
      precondition(bad.0 == 416)
    }
    let unknown = try await load("video-2.m4s", nil)
    precondition(unknown.0 == 404)
    let host = "Host: 127.0.0.1:1234\r\n\r\n"
    let invalid = try? DashRequest(header: "GET /other/master.m3u8 HTTP/1.1\r\n" + host, token: "ok", port: 1234)
    precondition(invalid == nil)
    for status in [200, 206, 416] {
      let response = HTTPURLResponse(url: source.url, statusCode: status,
        httpVersion: "HTTP/1.1", headerFields: ["Content-Range":"bytes 0-8/10"])!
      let bad = try? DashReply.validate(response, range: 0..<10)
      precondition(bad == nil)
    }
    server.cancel(closing: false)
    await media.cancel(closing: false)
    let full = try await load("video-1.m4s", nil)
    precondition(full.0 == 200 && full.1 == bytes.suffix(from: start))
    var other = bytes
    other[1] ^= 1
    let changed = MediaFixture(other)
    let fresh = try await fixture.refresh()
    let invalidMedia = try DashMedia(index: index, identity: identity, endpoints: fresh,
      read: { try await changed.fetch($0, $1) }, renew: { [] })
    do {
      _ = try await invalidMedia.bytes(0, offset: 0, end: 1, initial: true)
      preconditionFailure("accepted another source with the same length")
    } catch DashError.mismatch(.identity) {}
    let interrupted = try DashMedia(index: index, identity: identity, endpoints: fresh,
      read: { _, _ in
        try await Task.sleep(nanoseconds: 1_000_000_000)
        throw DashError.upstreamTimeout
      }, renew: { [] })
    let old = Task { try await interrupted.bytes(0, offset: 0, end: 1, initial: true) }
    try await Task.sleep(nanoseconds: 10_000_000)
    await interrupted.cancel(closing: true)
    do { _ = try await old.value; preconditionFailure("cancelled read delivered data") }
    catch DashError.cancelled {}
    await media.cancel(closing: true)
    let stale = try? await media.bytes(1, offset: 0, end: 1, initial: true)
    precondition(stale == nil)
  }

  static func testGeometry() {
    var g = VideoGeometry()
    g.viewport = CGSize(width: 400, height: 300)
    g.source = CGSize(width: 160, height: 90)
    let sizes: [(CGFloat, CGFloat)] = [
      (400,300),(400,225),(1600.0/3,300),(400,225),(1600.0/3,300),
      (160,90),(160,90),(400,300),(400,225)
    ]
    for (index, fit) in VideoGeometry.Fit.allCases.enumerated() {
      g.fit = fit
      precondition(abs(g.frame.width - sizes[index].0) < 0.001 && abs(g.frame.height - sizes[index].1) < 0.001)
      precondition(abs(g.frame.midX - 200) < 0.001 && abs(g.frame.midY - 150) < 0.001)
    }
    g.fit = .contain
    g.quarterTurns = 1
    precondition(g.frame.width == 168.75 && g.frame.height == 300)
    g.quarterTurns = 0
    g.flipX = true
    g.pinch(factor: 3, previous: CGPoint(x: 100, y: 150), current: CGPoint(x: 100, y: 150))
    precondition(g.zoom == 2 && g.offset.x == 100)
    g.pinch(factor: 1, previous: .zero, current: CGPoint(x: 9999, y: -9999))
    precondition(g.offset == CGPoint(x: 200, y: -75))
    g.shrink = true
    g.pinch(factor: 0.1, previous: .zero, current: .zero)
    precondition(g.zoom == 0.75 && g.offset == .zero)
    g.reset()
    precondition(g.zoom == 1 && g.flipX)
  }

  static func testLease() async throws {
    var raw = [String: Any]()
    let master = """
    #EXTM3U
    #EXT-X-VERSION:8
    #EXT-X-INDEPENDENT-SEGMENTS
    #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="audio",LANGUAGE="und",DEFAULT=YES,AUTOSELECT=YES,URI="audio.m3u8"
    #EXT-X-STREAM-INF:BANDWIDTH=200000,CODECS="hvc1.2.4.L30.B0,mp4a.40.2",VIDEO-RANGE=PQ,AUDIO="audio"
    video.m3u8

    """
    var lists = ["master.m3u8": master]
    for name in ["video", "audio"] {
      let (index, bytes) = try sample(name == "audio" ? "aac" : "pq")
      let mid = bytes.range(of: Data("sidx".utf8))!.lowerBound - 4
      let initData = bytes.subdata(in: 0..<mid)
      let endpoints: [[String: Any]] = [["address": "https://test.bilivideo.com/current",
                                        "headers": ["user-agent": "test"]]]
      raw[name] = [
        "original": initData, "initialization": initData, "initOffset": 0, "indexOffset": mid,
        "index": bytes.subdata(in: mid..<index.fragments[0].start), "total": bytes.count,
        "trackId": 1, "timescale": index.scale, "pts": 0, "dts": 0, "duration": 0, "size": 0,
        "flags": 0, "count": 2, "last": bytes.count - 1, "endpoints": endpoints
      ] as [String: Any]
      lists[name + ".m3u8"] = try String(contentsOfFile: "test/fixtures/ios/\(name).m3u8", encoding: .utf8)
    }
    raw["manifests"] = lists
    func open() throws -> DashLease {
      try DashLease(raw, renew: { _ in [] }, failure: { _ in preconditionFailure() })
    }
    let lease = try open()
    precondition(lease.manifest.hasPrefix("http://127.0.0.1:"))
    lease.close()
    lease.close()
    let network = raw
    // Match the Dart master writer across all supported audio declarations.
    func checkMaster(_ value: String, accepted: Bool) throws {
      var variants = lists
      variants["master.m3u8"] = value
      raw["manifests"] = variants
      defer { raw = network }
      do {
        try open().close()
        precondition(accepted, "accepted invalid master")
      } catch is DashError {
        precondition(!accepted, "rejected valid master")
      }
    }
    for (codec, channels) in [("fLaC", "2"), ("ec-3", "6"), ("ec-3", "16/JOC"),
                              ("ec-3", "255/JOC"), ("fLaC", "8")] {
      let value = master.replacingOccurrences(of: "mp4a.40.2", with: codec)
        .replacingOccurrences(of: ",URI=", with: ",CHANNELS=\"\(channels)\",URI=")
      try checkMaster(value, accepted: true)
    }
    for channels in ["0", "9", "0/JOC", "256/JOC", "6/OTHER", "1\n", ""] {
      let value = master.replacingOccurrences(of: ",URI=", with: ",CHANNELS=\"\(channels)\",URI=")
      try checkMaster(value, accepted: false)
    }
    func listening(_ codec: String) -> String {
      "#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-STREAM-INF:BANDWIDTH=102400,CODECS=\"\(codec)\"\naudio.m3u8\n"
    }
    for codec in ["mp4a.40.1", "mp4a.40.2", "mp4a.40.3", "mp4a.40.4",
                  "mp4a.40.5", "mp4a.40.29", "fLaC", "ec-3"] {
      try checkMaster(listening(codec), accepted: true)
    }
    for codec in ["mp4a.40.0", "mp4a.40.6", "mp4a.40.30", "hvc1", "fLaC,ec-3"] {
      try checkMaster(listening(codec), accepted: false)
    }
    try checkMaster(listening("ec-3").replacingOccurrences(of: "audio.m3u8", with: "video.m3u8"),
                    accepted: false)
    raw["offline"] = true
    do { try open().close(); preconditionFailure("mixed transport") } catch is DashError {}
    for (name, file) in [("video","pq"), ("audio","aac")] {
      var track = raw[name] as! [String: Any]
      track.removeValue(forKey: "endpoints")
      track["path"] = URL(fileURLWithPath: "test/fixtures/ios/\(file).mp4").path
      raw[name] = track
    }
    let local = try open()
    let reader = URLSession(configuration: .ephemeral)
    defer { reader.invalidateAndCancel(); local.close() }
    let base = URL(string: local.manifest)!.deletingLastPathComponent()
    for (name, file) in [("video","pq"), ("audio","aac")] {
      let (index, original) = try sample(file)
      for (i, fragment) in index.fragments.enumerated() {
        let path = base.appendingPathComponent("\(name)-\(i).m4s")
        let (data, response) = try await reader.data(from:path)
        precondition((response as? HTTPURLResponse)?.statusCode == 200)
        precondition(data == original.subdata(in: fragment.start..<(fragment.start + fragment.length)))
        await local.seek()
      }
    }
    local.close()
    var wrong = raw["video"] as! [String: Any]
    wrong["path"] = URL(fileURLWithPath: "test/fixtures/ios/hlg.mp4").path
    raw["video"] = wrong
    do { try open().close(); preconditionFailure("changed cached file") } catch is DashError {}
    raw = network
    lists["master.m3u8"] = master.replacingOccurrences(of: "audio.m3u8", with: "https://example.org/audio.m3u8")
    raw["manifests"] = lists
    do { try open().close(); preconditionFailure("accepted external master") } catch is DashError {}
    lists["master.m3u8"] = master
    lists["video.m3u8"]! += "#EXT-X-ENDLIST\n"
    raw["manifests"] = lists
    do { try open().close(); preconditionFailure("accepted inconsistent playlist") } catch is DashError {}
    for url in ["http://a.bilivideo.com/", "https://test.bilivideo.com.evil.example/",
                "https://user@test.bilivideo.com/", "https://127.0.0.1:1234/"] {
      let source = try? DashEndpoint(address: url, headers: [:])
      precondition(source == nil)
    }
  }

  static func sample(_ name: String) throws -> (DashIndex, Data) {
    let data = try Data(contentsOf: URL(fileURLWithPath: "test/fixtures/ios/\(name).mp4"))
    let start = data.range(of: Data("sidx".utf8))!.lowerBound - 4
    let end = data.range(of: Data("moof".utf8))!.lowerBound - 4
    let index = try DashIndex(sidx: data.subdata(in: start..<end), start: start,
                              trackID: 1, scale: name == "aac" ? 48000 : 12800, pts: 0, dts: 0)
    return (index, data)
  }

  static func testDashIndex() throws {
    for name in ["pq", "hlg", "aac"] {
      let (index, data) = try sample(name)
      let audio = name == "aac"
      precondition(index.fragments.count == 2)
      precondition(index.fragments.map(\.duration) == (audio ? [48128,47936] : [12800,12800]))
      let playlist = try index.playlist(prefix: audio ? "audio" : "video", target: 2)
      let oracle = try String(contentsOfFile: "test/fixtures/ios/\(audio ? "audio" : "video").m3u8",
                              encoding: .utf8)
      precondition(playlist == oracle)
      for item in index.fragments {
        var prefix = data.subdata(in: item.start..<(item.start + item.length))
        let payload = prefix.range(of: Data("mdat".utf8))!.upperBound
        prefix = prefix.prefix(payload)
        try index.validate(prefix, fragment: item)
        let track = prefix.range(of: Data("tfhd".utf8))!.upperBound + 7
        prefix[track] ^= 1
        do {
          try index.validate(prefix, fragment: item)
          preconditionFailure("accepted changed track")
        } catch is DashError {}
      }
    }
  }

  static func testPortraitTail() async throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: "test/fixtures/ios/portrait60.mp4"))
    let start = data.range(of: Data("sidx".utf8))!.lowerBound - 4
    let end = data.range(of: Data("moof".utf8))!.lowerBound - 4
    let sidx = data.subdata(in: start..<end)
    func makeIndex(_ bytes: Data) throws -> DashIndex {
      try DashIndex(sidx: bytes, start: start, trackID: 1, scale: 16000, pts: 533, dts: 0, isVideo: true)
    }
    let index = try makeIndex(sidx)
    precondition(index.fragments.map(\.duration) == [80000, 80000, 80000, 80000, 59201])
    for f in index.fragments {
      try index.validate(data.subdata(in: f.start..<(f.start + f.length)), fragment: f)
    }
    let f = index.fragments.last!
    let tail = data.subdata(in: f.start..<(f.start + f.length))
    let trun = tail.range(of: Data("trun".utf8))!.upperBound
    let tfdt = tail.range(of: Data("tfdt".utf8))!.upperBound
    try await testPortraitRequests(index, data, sidx: start, corrupt: f.start + tfdt + 11)
    let lastOffset = trun + 24 + 221 * 12
    for offset in [lastOffset, tfdt + 8, trun + 20, trun + 24] {
      var bad = tail
      bad[offset + 3] &+= 1
      do {
        try index.validate(bad, fragment: f)
        preconditionFailure("invalid final fragment accepted at \(offset)")
      } catch is DashError {}
    }
    var changed = sidx
    changed[40 + 4 * 12 + 7] += 1
    let longer = try makeIndex(changed)
    var bad = tail
    bad[lastOffset + 3] += 1
    do {
      try longer.validate(bad, fragment: longer.fragments.last!)
      preconditionFailure("accepted decode difference above measured sample spread")
    } catch is DashError {}
  }

  private final class RequestFailures: @unchecked Sendable {
    private let lock = NSLock()
    private var values = [DashRequestFailure]()
    func append(_ value: DashRequestFailure) {
      lock.lock()
      defer { lock.unlock() }
      values.append(value)
    }
    var reported: [DashRequestFailure] {
      lock.lock()
      defer { lock.unlock() }
      return values
    }
  }

  static func testPortraitRequests(_ index: DashIndex, _ data: Data, sidx: Int, corrupt: Int) async throws {
    let identity = try DashSourceIdentity(total: data.count, initialization: data.prefix(sidx),
      initOffset: 0, sidx: data.subdata(in: sidx..<index.fragments[0].start), indexOffset: sidx)
    let fixture = MediaFixture(data)
    let media = try DashMedia(index: index, identity: identity, endpoints: await fixture.refresh(),
      read: { try await fixture.fetch($0, $1) }, renew: { [] })
    let failures = RequestFailures()
    let resources = Dictionary(uniqueKeysWithValues: index.fragments.indices.map {
      ("video-\($0).m4s", DashResource.segment(media, $0))
    })
    let server = try DashServer(resources: resources, failure: failures.append)
    let session = URLSession(configuration: .ephemeral)
    defer {
      session.invalidateAndCancel()
      server.cancel(closing: true)
    }
    func request(_ i: Int, suffix: Bool = false) async throws -> (Int, Data) {
      let base = URL(string: server.manifest)!.deletingLastPathComponent()
      var request = URLRequest(url: base.appendingPathComponent("video-\(i).m4s"), timeoutInterval: 4)
      if suffix { request.setValue("bytes=-8", forHTTPHeaderField: "Range") }
      let (body, response) = try await session.data(for: request)
      return ((response as! HTTPURLResponse).statusCode, body)
    }
    await fixture.corrupt(at: corrupt)
    let bad = try await request(4, suffix: true)
    precondition(bad.0 == 502 && bad.1.isEmpty)
    // A retry must read a fresh header. A seek can also visit the same tail.
    for i in [4, 0, 1, 2, 3, 4] {
      let reply = try await request(i)
      let f = index.fragments[i]
      precondition(reply.0 == 200 && reply.1 == data.subdata(in: f.start..<(f.start + f.length)))
    }
    let reported = failures.reported
    precondition(reported.count == 1 && reported[0].segment?.video == true &&
      reported[0].segment?.number == 4 && reported[0].error == .mismatch(.timing) &&
      reported[0].error.kind == "contentMismatch")
    await media.cancel(closing: true)
  }

  static func testReorderedVideo() throws {
    let file = URL(fileURLWithPath: "test/fixtures/ios/avc60.mp4")
    let data = try Data(contentsOf: file)
    let sidx = data.range(of: Data("sidx".utf8))!.lowerBound - 4
    let end = data.range(of: Data("moof".utf8))!.lowerBound - 4
    let index = try DashIndex(sidx: data.subdata(in: sidx..<end), start: sidx, trackID: 1,
                              scale: 16000, pts: 528, dts: 0, isVideo: true)
    precondition(index.fragments.count == 2)
    for f in index.fragments {
      let fragment = data.subdata(in: f.start..<(f.start + f.length))
      try index.validate(fragment, fragment: f)
      let p = fragment.range(of: Data("trun".utf8))!.upperBound
      // 60 explicit (duration, size, composition offset) records.
      precondition(Array(fragment[p..<(p+8)]) == [0,0,11,5,0,0,0,60])
      for delta in [16,17] {
        var changed = fragment
        for i in 0..<60 {
          let at = p + 24 + i * 12
          var cto = changed[at..<(at+4)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
          cto = (cto + UInt32(delta)).bigEndian
          withUnsafeBytes(of: &cto) { changed.replaceSubrange(at..<(at+4), with: $0) }
        }
        let allowed = delta == 16 && f.dts != 0
        do {
          try index.validate(changed, fragment: f)
          precondition(allowed, "unbounded or unanchored presentation shift")
        } catch is DashError {
          precondition(!allowed, "rejected rounded presentation timestamps")
        }
      }
      var bad = fragment
      bad[bad.range(of: Data("tfdt".utf8))!.upperBound + 11] ^= 1
      do {
        try index.validate(bad, fragment: f)
        preconditionFailure("accepted changed decode time")
      } catch is DashError {}
    }
  }

  static func testWire() throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: "test/fixtures/ios/player_wire.json"))
    let vectors = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]
    var wire: PlayerWire?
    var opened = 0
    for vector in vectors {
      var raw = vector
      raw["protocolVersion"] = 2
      raw["sessionId"] = 7
      raw["session"] = 10
      raw["requestId"] = raw["seq"]
      raw["args"] = [:] as [String: Any]
      let cmd = PlayerWire.Command(raw)!
      let accepted: Bool
      if cmd.method == "open" {
        wire = PlayerWire(cmd)
        accepted = wire != nil
        opened += 1
      } else {
        accepted = wire!.accept(cmd)
      }
      precondition(accepted == (vector["accepted"] as! Bool))
      if accepted && cmd.method == "attach" {
        let event = wire!.event(["session": 10, "event": "layer", "readyForDisplay": true])
        precondition(event?["generation"] as? Int == 2)
        _ = wire!.event(["session": 10, "event": "completed"])
        precondition(wire!.snapshot().count == 1)
      }
      precondition(wire!.event(["session": 11, "event": "ready"]) == nil)
      precondition(cmd.reply(true)["requestId"] as? Int == cmd.sequence)
      raw["protocolVersion"] = 1
      precondition(PlayerWire.Command(raw) == nil)
    }
    precondition(opened == 1 && wire!.event(["session": 10, "event": "ready"]) == nil)
  }
}
