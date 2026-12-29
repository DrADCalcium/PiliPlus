import AVFoundation
import CoreMedia
import CoreVideo
import Foundation

/// One AVPlayer item lifetime. Media logic only: it never imports UIKit or
/// AppKit, so a future macOS host can attach `player` to its own layer.
///
/// All state is mutated on the main queue. KVO and notification callbacks are
/// re-dispatched to main and dropped once `release()` ran, so a replaced
/// session can never emit late events or keep playing audio.
final class AVPlaybackSession {
  typealias Emit = (_ event: [String: Any]) -> Void

  private struct VideoTrackEvidence {
    let codecs: [String]
    let dolbyVisionCodec: Bool
    let hdrCharacteristic: Bool
  }

  let id: Int
  let player = AVPlayer()
  private let emit: Emit
  private var item: AVPlayerItem?
  private var observations: [NSKeyValueObservation] = []
  private var timeObserver: Any?
  private var tokens: [NSObjectProtocol] = []
  private var audioGroup: AVMediaSelectionGroup?
  private var videoEvidence: VideoTrackEvidence?
  private var isLocalFile = false
  private(set) var audioOnly = false
  private var live = false
  private var pendingStart: CMTime?
  private var startRequested = false
  private var startSeekInFlight = false
  private var seekSerial = 0
  private var seeking = false
  private var timing = PlayerTiming()
  private var stalled = 0
  private var videoOutput: AVPlayerItemVideoOutput?
  private var frameTolerance = 0.0
  private var pausedFrame: (time: CMTime, pixel: CVPixelBuffer)?
  private var startFailed = false
  private var readyTimeout: DispatchWorkItem?
  private var lastPlaying: Bool?
  private var lastBuffering: Bool?
  private var buffer = PlaybackBuffer()
  private var bufferUpdate: DispatchWorkItem?
  private var reportedReady = false
  private(set) var released = false

  init(id: Int, emit: @escaping Emit) {
    self.id = id
    self.emit = emit
    player.allowsExternalPlayback = false
    player.automaticallyWaitsToMinimizeStalling = true
  }

  private func send(_ name: String, _ values: [String: Any] = [:]) {
    guard !released else { return }
    var event = values
    event["session"] = id
    event["event"] = name
    emit(event)
  }

  /// Runs `body` on main only while this session is still alive.
  private func onMain(_ body: @escaping (AVPlaybackSession) -> Void) {
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.released else { return }
      body(self)
    }
  }

  // MARK: Open

  /// Use the app's fixed media headers only for known Bilibili CDN hosts.
  /// Never accept arbitrary headers or credentials from a channel argument.
  private static func assetOptions(for url: URL, audioOnly: Bool) -> [String: Any] {
    var options: [String: Any] = [:]
    // A standalone Bilibili audio track includes its initialization segment,
    // but often has a segment extension and a generic binary content type.
    if #available(iOS 17.0, macOS 14.0, *), audioOnly, url.pathExtension.lowercased() == "m4s" {
      options[AVURLAssetOverrideMIMETypeKey] = "audio/mp4"
    }
    guard url.scheme == "https" else { return options }
    options[AVURLAssetHTTPCookiesKey] = [HTTPCookie]()
    guard (try? DashEndpoint(address: url.absoluteString, headers: [:])) != nil
    else { return options }
    let agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
      + "(KHTML, like Gecko) Version/15.2 Safari/605.1.15"
    var fields = ["Referer": "https://www.bilibili.com"]
    if #available(iOS 16.0, macOS 13.0, *) {
      options[AVURLAssetHTTPUserAgentKey] = agent
    } else {
      fields["User-Agent"] = agent
    }
    // AVFoundation has no public Referer option. Forwarding is best effort.
    options["AVURLAssetHTTPHeaderFieldsKey"] = fields
    return options
  }

  func open(
    url: URL, start: Double?, timeout: TimeInterval, sdrCaptureRate: Double? = nil,
    audioOnly: Bool = false, live: Bool = false
  ) {
    guard !released, item == nil else { return }
    self.audioOnly = audioOnly
    self.live = live
    isLocalFile = url.isFileURL
    let asset = AVURLAsset(url: url, options: Self.assetOptions(for: url, audioOnly: audioOnly))
    let item = AVPlayerItem(asset: asset)
    // An auxiliary output is never attached to HDR, Dolby Vision, or an
    // unclassified file. AVPlayerLayer remains the only continuous renderer.
    if let fps = sdrCaptureRate, fps.isFinite, (1...120).contains(fps),
       !audioOnly, url.scheme == "http", url.host == "127.0.0.1" {
      let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
      ])
      output.suppressesPlayerRendering = false
      item.add(output)
      videoOutput = output
      frameTolerance = 1 / fps + 0.002
    }
    item.preferredForwardBufferDuration = 0
    self.item = item
    if !live, let start, start.isFinite, start > 0 {
      pendingStart = CMTime(seconds: start, preferredTimescale: 600)
      startRequested = true
    }
    observe(item)
    player.replaceCurrentItem(with: item)
    let work = DispatchWorkItem { [weak self] in
      guard let self, !self.released, !self.reportedReady, !self.startFailed else { return }
      if self.startRequested { self.startFailed = true }
      self.send("error", ["code": "timeout", "message": "系统播放器打开超时"])
    }
    readyTimeout = work
    DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
  }

  private func observe(_ item: AVPlayerItem) {
    observations.append(item.observe(\.status, options: [.new]) { [weak self] _, _ in
      self?.onMain { $0.statusChanged() }
    })
    observations.append(
      item.observe(\.loadedTimeRanges, options: [.new]) { [weak self] _, _ in
        self?.onMain { $0.bufferChanged() }
      })
    observations.append(
      item.observe(\.isPlaybackBufferEmpty, options: [.new]) { [weak self] _, _ in
        self?.onMain { $0.bufferingChanged() }
      })
    observations.append(
      item.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] _, _ in
        self?.onMain { $0.bufferingChanged() }
      })
    observations.append(item.observe(\.presentationSize, options: [.new]) { [weak self] _, _ in
      self?.onMain { $0.sizeChanged() }
    })
    observations.append(item.observe(\.duration, options: [.new]) { [weak self] _, _ in
      self?.onMain { $0.durationChanged() }
    })
    observations.append(
      player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
        self?.onMain { $0.timeControlChanged() }
      })
    let center = NotificationCenter.default
    tokens.append(
      center.addObserver(
        forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
      ) { [weak self] _ in self?.onMain { $0.send("completed") } })
    tokens.append(
      center.addObserver(
        forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
      ) { [weak self] _ in
        self?.onMain { $0.send("error", ["code": "playback", "message": "系统播放器播放中断"]) }
      })
    tokens.append(
      center.addObserver(forName: .AVPlayerItemPlaybackStalled, object: item, queue: .main) {
        [weak self] _ in self?.onMain { $0.stalled += 1 }
      })
    let interval = CMTime(value: 1, timescale: 4)
    timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) {
      [weak self] time in
      guard let self, !self.released, !self.seeking, !self.startSeekInFlight,
            let value = Self.seconds(time) else { return }
      self.send("position", ["position": Int(value * 1000)])
    }
  }

  // MARK: State

  private func statusChanged() {
    guard let item else { return }
    switch item.status {
    case .readyToPlay:
      guard !reportedReady, !startSeekInFlight, !startFailed else { return }
      loadMetadata(item)
      if let start = pendingStart {
        pendingStart = nil
        startSeekInFlight = true
        player.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero) {
          [weak self] finished in
          self?.onMain { $0.startSeekFinished(finished) }
        }
      } else {
        sendReady()
      }
    case .failed:
      readyTimeout?.cancel()
      readyTimeout = nil
      startSeekInFlight = false
      let alreadyFailed = startFailed
      if startRequested { startFailed = true }
      // The localized description can include a file path; do not forward it.
      let code = (item.error as NSError?)?.code ?? 0
      if alreadyFailed { return }
      send("error", ["code": "item", "message": "系统播放器无法打开此资源 (\(code))"])
    default:
      break
    }
  }

  private func startSeekFinished(_ finished: Bool) {
    guard !released, startSeekInFlight else { return }
    startSeekInFlight = false
    guard finished, let item, item.status != .failed else {
      failStart()
      return
    }
    sendReady()
  }

  private func failStart() {
    guard !released, !reportedReady, !startFailed else { return }
    startFailed = true
    readyTimeout?.cancel()
    readyTimeout = nil
    send("error", ["code": "seek", "message": "系统播放器定位失败"])
  }

  /// Item readiness only. Layer readiness and dynamic range come separately.
  private func sendReady() {
    guard !released, !reportedReady, !startFailed, let item, item.status != .failed
    else { return }
    reportedReady = true
    readyTimeout?.cancel()
    readyTimeout = nil
    var values: [String: Any] = ["tracks": audioTracks()]
    if !live, let d = Self.seconds(item.duration) { values["duration"] = Int(d * 1000) }
    if !audioOnly {
      let size = item.presentationSize
      values["width"] = Int(size.width)
      values["height"] = Int(size.height)
    }
    if let p = Self.seconds(player.currentTime()) { values["position"] = Int(p * 1000) }
    send("ready", values)
    sendBuffer()
    timeControlChanged()
  }

  // HLS may issue a burst of incremental changes for a single media segment.
  // Publish at most four per second, with immediate updates at open and seek.
  private func bufferChanged() {
    guard reportedReady, !seeking, bufferUpdate == nil else { return }
    let work = DispatchWorkItem { [weak self] in
      self?.bufferUpdate = nil
      self?.sendBuffer()
    }
    bufferUpdate = work
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(250), execute: work)
  }

  private func sendBuffer() {
    guard !released, !seeking, let item, let at = Self.seconds(player.currentTime()) else { return }
    let ranges = item.loadedTimeRanges.map { value -> (Double, Double) in
      let span = value.timeRangeValue
      return (span.start.seconds, CMTimeRangeGetEnd(span).seconds)
    }
    if let ms = buffer.update(at: at, ranges: ranges) { send("buffer", ["buffer": ms]) }
  }

  private func bufferingChanged() {
    let buffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
      || (player.timeControlStatus == .playing && item?.isPlaybackBufferEmpty == true
          && item?.isPlaybackLikelyToKeepUp != true)
    guard buffering != lastBuffering else { return }
    lastBuffering = buffering
    send("buffering", ["buffering": buffering])
  }

  private func timeControlChanged() {
    let playing = player.timeControlStatus != .paused
    if playing != lastPlaying {
      lastPlaying = playing
      send("playing", ["playing": playing])
    }
    bufferingChanged()
  }

  private func sizeChanged() {
    guard !audioOnly, let size = item?.presentationSize, size.width > 0, size.height > 0
    else { return }
    send("size", ["width": Int(size.width), "height": Int(size.height)])
  }

  private func durationChanged() {
    guard !live, let item, let d = Self.seconds(item.duration) else { return }
    send("duration", ["duration": Int(d * 1000)])
  }

  // MARK: Audio tracks (embedded media selection only)

  /// 本地文件沿用同步读取；网络清单的轨道元数据放到后台加载，避免阻塞主线程。
  private func loadMetadata(_ item: AVPlayerItem) {
    if isLocalFile {
      loadAudioGroup(item)
      if !audioOnly, videoEvidence == nil {
        videoEvidence = Self.videoEvidence(
          from: item.asset.tracks(withMediaType: .video)
        )
      }
      return
    }
    loadAudioGroupAsync(item.asset)
    if !audioOnly { loadVideoEvidenceAsync(item.asset) }
  }

  private func loadAudioGroup(_ item: AVPlayerItem) {
    audioGroup = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible)
  }

  private func loadAudioGroupAsync(_ asset: AVAsset) {
    DispatchQueue.global(qos: .userInitiated).async {
      let group = asset.mediaSelectionGroup(forMediaCharacteristic: .audible)
      DispatchQueue.main.async { [weak self] in
        guard let self, !self.released, self.item != nil else { return }
        self.audioGroup = group
        guard group != nil else { return }
        self.send("tracks", ["tracks": self.audioTracks()])
      }
    }
  }

  private func loadVideoEvidenceAsync(_ asset: AVAsset) {
    if #available(iOS 16.0, macOS 13.0, *) {
      asset.loadTracks(withMediaType: .video) { tracks, _ in
        guard let tracks else { return }
        DispatchQueue.global(qos: .utility).async {
          let evidence = Self.videoEvidence(from: tracks)
          DispatchQueue.main.async { [weak self] in
            guard let self, !self.released, self.item != nil else { return }
            self.videoEvidence = evidence
          }
        }
      }
      return
    }
    asset.loadValuesAsynchronously(forKeys: ["tracks"]) {
      DispatchQueue.global(qos: .utility).async {
        let tracks = asset.tracks(withMediaType: .video)
        let evidence = Self.videoEvidence(from: tracks)
        DispatchQueue.main.async { [weak self] in
          guard let self, !self.released, self.item != nil else { return }
          self.videoEvidence = evidence
        }
      }
    }
  }

  private static func videoEvidence(from tracks: [AVAssetTrack]) -> VideoTrackEvidence? {
    guard let track = tracks.first else { return nil }
    let codecs = (track.formatDescriptions as? [CMFormatDescription] ?? []).map {
      CMFormatDescriptionGetMediaSubType($0)
    }
    return VideoTrackEvidence(
      codecs: codecs.map(Self.fourCC),
      dolbyVisionCodec: codecs.contains { $0 == 0x6476_6831 || $0 == 0x6476_6865 },
      hdrCharacteristic: track.hasMediaCharacteristic(.containsHDRVideo)
    )
  }

  private func audioTracks() -> [[String: Any]] {
    guard let item, let group = audioGroup else { return [] }
    let selected = item.currentMediaSelection.selectedMediaOption(in: group)
    return group.options.enumerated().map { index, option in
      [
        "index": index,
        "title": option.displayName,
        "language": option.extendedLanguageTag ?? option.locale?.identifier ?? "",
        "selected": option == selected,
      ]
    }
  }

  // MARK: Commands

  private var rate_: Float = 1

  // Query the live objects on return from suspension. KVO callbacks can
  // still be queued and a waiting player can have a non-zero requested rate.
  func playbackHealth() -> [String: Any] {
    var health: [String: Any] = [
      "failed": released || item == nil || player.currentItem !== item
        || player.status == .failed || item?.status == .failed,
      "ready": player.status == .readyToPlay && item?.status == .readyToPlay,
      "playing": player.timeControlStatus == .playing,
      "waiting": player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
    ]
    if let at = Self.seconds(player.currentTime()) { health["position"] = Int(at * 1000) }
    return health
  }

  func play() {
    guard !released, item != nil else { return }
    pausedFrame = nil
    player.play()
    // iOS 15 lacks defaultRate, so reapply the selected speed on resume.
    if #unavailable(iOS 16.0, macOS 13.0), rate_ != 1 { player.rate = rate_ }
  }

  func pause() {
    guard !released else { return }
    player.pause()
  }

  func setRate(_ rate: Float) -> Bool {
    guard !released, item != nil, rate.isFinite, rate > 0, rate <= 4 else { return false }
    rate_ = rate
    if #available(iOS 16.0, macOS 13.0, *) { player.defaultRate = rate }
    if player.timeControlStatus != .paused { player.rate = rate }
    return true
  }

  func setVolume(_ volume: Float) {
    guard !released, volume.isFinite else { return }
    player.volume = min(max(volume, 0), 1)
  }

  /// Completes with false when superseded, cancelled or released.
  func seek(milliseconds: Int, done: @escaping (Bool) -> Void) {
    guard !released, !live, item != nil, milliseconds >= 0 else { return done(false) }
    pausedFrame = nil
    seeking = true
    seekSerial &+= 1
    let currentSeek = seekSerial
    timing.begin(currentSeek)
    let time = CMTime(value: CMTimeValue(milliseconds), timescale: 1000)
    player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
      DispatchQueue.main.async {
        guard let self, !self.released else { return done(false) }
        self.timing.finish(currentSeek, success: finished)
        if self.seekSerial == currentSeek {
          self.seeking = false
          self.sendBuffer()
        }
        done(finished && self.seekSerial == currentSeek)
      }
    }
  }

  /// Synchronous sampling at the tap, followed by off-main PNG encoding.
  /// Seeking and resuming invalidate the one retained paused-frame sample.
  func sdrFrame() -> CVPixelBuffer? {
    guard !released, !seeking, reportedReady, !startSeekInFlight,
          let output = videoOutput, player.currentItem === item else { return nil }
    let target = player.currentTime()
    guard let requested = Self.seconds(target) else { return nil }
    if let cached = pausedFrame, player.rate == 0, CMTimeCompare(cached.time, target) == 0 {
      return cached.pixel
    }
    pausedFrame = nil
    var displayed = CMTime.invalid
    guard let pixel = output.copyPixelBuffer(forItemTime: target, itemTimeForDisplay: &displayed),
          let actual = Self.seconds(displayed), abs(actual - requested) <= frameTolerance,
          CVPixelBufferGetWidth(pixel) > 0, CVPixelBufferGetHeight(pixel) > 0 else { return nil }
    if let transfer = CVBufferCopyAttachment(pixel, kCVImageBufferTransferFunctionKey, nil),
       !CFEqual(transfer, kCVImageBufferTransferFunction_ITU_R_709_2) { return nil }
    if player.rate == 0 { pausedFrame = (target, pixel) }
    return pixel
  }

  func selectAudio(index: Int) -> Bool {
    guard !released, let item, let group = audioGroup,
      group.options.indices.contains(index)
    else { return false }
    item.select(group.options[index], in: group)
    send("tracks", ["tracks": audioTracks()])
    return true
  }

  // The AVFoundation access log may be unavailable for local files. Only
  // read counters from the latest event, never the event URL or user agent.
  func performance() -> [String: Any] {
    var data = timing.values
    data["stallNotifications"] = stalled
    if let events = item?.accessLog()?.events, let last = events.last {
      data["logEvents"] = events.count
      if last.numberOfDroppedVideoFrames >= 0 { data["logDrops"] = last.numberOfDroppedVideoFrames }
      if last.numberOfStalls >= 0 { data["logStalls"] = last.numberOfStalls }
    }
    return data
  }

  // MARK: Evidence

  /// Declared format only. Neither field proves the display switched range
  /// or that Dolby Vision metadata was applied to a presented frame.
  /// HLS 轨道尚未加载或为空时只返回基础字段，不在主线程读取网络元数据。
  func evidence() -> [String: Any] {
    var values: [String: Any] = [
      "eligibleForHDR": AVPlayer.eligibleForHDRPlayback,
      "itemReady": reportedReady,
      "audioOnly": audioOnly,
      "rate": Double(player.rate),
      "live": live,
      "actualDynamicRange": "unknown",
      "sdrCapture": videoOutput != nil,
    ]
    guard let track = videoEvidence else { return values }
    values["codecs"] = track.codecs
    values["dolbyVisionCodec"] = track.dolbyVisionCodec
    values["hdrCharacteristic"] = track.hdrCharacteristic
    return values
  }

  private static func fourCC(_ code: FourCharCode) -> String {
    let bytes = [24, 16, 8, 0].map { UInt8((code >> $0) & 0xff) }
    return String(bytes: bytes, encoding: .ascii) ?? "?"
  }

  // MARK: Release

  /// Idempotent. Unbinds every observer and pending command before the item
  /// is dropped so no audio or late event survives a switch.
  func release() {
    guard !released else { return }
    released = true
    bufferUpdate?.cancel()
    bufferUpdate = nil
    readyTimeout?.cancel()
    readyTimeout = nil
    player.pause()
    pausedFrame = nil
    if let videoOutput { item?.remove(videoOutput) }
    videoOutput = nil
    item?.cancelPendingSeeks()
    item?.asset.cancelLoading()
    observations.forEach { $0.invalidate() }
    observations.removeAll()
    if let timeObserver { player.removeTimeObserver(timeObserver) }
    timeObserver = nil
    tokens.forEach { NotificationCenter.default.removeObserver($0) }
    tokens.removeAll()
    player.replaceCurrentItem(with: nil)
    item = nil
    audioGroup = nil
    videoEvidence = nil
    isLocalFile = false
    pendingStart = nil
    startSeekInFlight = false
  }

  private static func seconds(_ time: CMTime) -> Double? {
    guard time.isValid, time.isNumeric, !time.isIndefinite else { return nil }
    let value = time.seconds
    return value.isFinite && value >= 0 ? value : nil
  }
}
