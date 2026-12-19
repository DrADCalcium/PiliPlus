#if os(iOS)
import AVFoundation
import CoreImage
import Flutter
import UIKit

/// The Runner PiP adapter can borrow the last IOSurface while it owns PiP.
/// No FlutterTexture, texture registration, or Dart frame notifications.
public enum PiliNativeFrames {
  private static var active = [Int64: (generation: UInt64, buffer: CVPixelBuffer?)]()
  private static let lock = NSLock()
  private static var serial: UInt64 = 0
  public static var onFrame: ((Int64, UInt64) -> Void)?
  public static var onClose: ((Int64, UInt64) -> Void)?
  private static var requested: Int64?

  public static func observe(_ id: Int64?) {
    lock.lock()
    requested = id
    lock.unlock()
  }

  public static func generation(for id: Int64) -> UInt64? {
    lock.lock()
    defer { lock.unlock() }
    return active[id]?.generation
  }

  public static func buffer(for id: Int64, generation: UInt64) -> CVPixelBuffer? {
    lock.lock()
    defer { lock.unlock() }
    guard let item = active[id], item.generation == generation else { return nil }
    return item.buffer
  }

  fileprivate static func register(_ id: Int64) -> UInt64 {
    lock.lock()
    defer { lock.unlock() }
    serial &+= 1
    active[id] = (serial, nil)
    return serial
  }

  fileprivate static func set(_ buffer: CVPixelBuffer?, id: Int64, generation: UInt64) {
    lock.lock()
    guard active[id]?.generation == generation else { lock.unlock(); return }
    let watching = requested == id
    if let buffer {
      active[id] = (generation, buffer)
    } else {
      active[id] = nil
      if watching { requested = nil }
    }
    lock.unlock()
    if watching {
      if buffer != nil { onFrame?(id, generation) } else { onClose?(id, generation) }
    }
  }
}

/// Reparent one layer on a host rebuild. A disappearing old platform view
/// must never flush the new host's current frame.
final class SdrDisplay {
  let layer = AVSampleBufferDisplayLayer()
  private let key: Int64
  private let generation: UInt64
  private var closed = false
  private var format: CMVideoFormatDescription?
  private var size = CGSize.zero
  private var latest: CVPixelBuffer?
  private var queued = false
  private let lock = NSLock()
  private weak var host: SdrVideoView?

  init(key: Int64) {
    self.key = key
    generation = PiliNativeFrames.register(key)
    layer.videoGravity = .resize
    layer.backgroundColor = UIColor.black.cgColor
  }

  func currentFrame() -> CVPixelBuffer? {
    PiliNativeFrames.buffer(for: key, generation: generation)
  }

  static func encode(_ frame: CVPixelBuffer) -> Data? {
    autoreleasepool {
      guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
      let context = CIContext(options: [.cacheIntermediates: false])
      return context.pngRepresentation(of: CIImage(cvPixelBuffer: frame), format: .RGBA8,
                                       colorSpace: space, options: [:])
    }
  }

  func mount(_ view: SdrVideoView) {
    host = view
    view.videoSize = size
    view.layer.addSublayer(layer)
    view.setNeedsLayout()
  }

  func close() {
    lock.lock()
    guard !closed else { lock.unlock(); return }
    closed = true
    latest = nil
    lock.unlock()
    PiliNativeFrames.set(nil, id: key, generation: generation)
    layer.flushAndRemoveImage()
    layer.removeFromSuperlayer()
    host = nil
  }

  func submit(_ buffer: CVPixelBuffer) {
    lock.lock()
    guard !closed else { lock.unlock(); return }
    latest = buffer
    let scheduled = queued
    queued = true
    lock.unlock()
    if !scheduled { DispatchQueue.main.async { [weak self] in self?.present() } }
  }

  private func present() {
    lock.lock()
    let next = latest
    latest = nil
    queued = false
    lock.unlock()
    guard let next else { return }
    let dimensions = CGSize(width: CVPixelBufferGetWidth(next), height: CVPixelBufferGetHeight(next))
    if dimensions != size || format == nil {
      layer.flush()
      format = nil
      guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
        imageBuffer: next, formatDescriptionOut: &format) == noErr else { return }
      size = dimensions
      host?.videoSize = size
    }
    guard let format else { return }
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                   decodeTimeStamp: .invalid)
    var sample: CMSampleBuffer?
    guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: next,
      formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
      let sample else { return }
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
      let item = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(item, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                           Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    if layer.status == .failed { layer.flush() }
    layer.enqueue(sample)
    PiliNativeFrames.set(next, id: key, generation: generation)
  }
}

final class SdrVideoView: UIView {
  var videoSize = CGSize.zero {
    didSet {
      (superview as? VideoViewport)?.setVideoSize(videoSize)
      setNeedsLayout()
    }
  }
  weak var display: SdrDisplay?
  override func layoutSubviews() {
    super.layoutSubviews()
    guard let output = display?.layer, output.superlayer === layer else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    output.frame = bounds
    CATransaction.commit()
  }
}

final class SdrPlatformView: NSObject, FlutterPlatformView {
  private let host: SdrVideoView
  private let surface: UIView
  init(frame: CGRect, display: SdrDisplay?, arguments: Any?) {
    host = SdrVideoView(frame: frame)
    surface = VideoViewport.wrap(host, args: arguments)
    super.init()
    host.clipsToBounds = true
    host.display = display
    display?.mount(host)
  }
  func view() -> UIView { surface }
}
#endif
