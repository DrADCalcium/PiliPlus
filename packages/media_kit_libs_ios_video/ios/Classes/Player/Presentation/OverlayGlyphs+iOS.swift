#if os(iOS)
import UIKit

extension UIColor {
  convenience init(piliARGB color: UInt32) {
    self.init(red: CGFloat((color >> 16) & 255) / 255,
              green: CGFloat((color >> 8) & 255) / 255,
              blue: CGFloat(color & 255) / 255, alpha: CGFloat(color >> 24) / 255)
  }
}

extension UIFont {
  static func playerFont(_ size: CGFloat, weight: Int) -> UIFont {
    let weights: [UIFont.Weight] = [.ultraLight, .thin, .light, .regular, .medium,
                                    .semibold, .bold, .heavy, .black]
    return .systemFont(ofSize: size, weight: weights[min(8, max(0, weight))])
  }
}

/// Cache immutable glyph images, never video frames. The cache can shed
/// offscreen images on memory pressure without invalidating an active layer.
final class OverlayGlyphs {
  private let cache = NSCache<NSString, UIImage>()
  private let worker = DispatchQueue(label: "piliplus.overlay.font", qos: .userInitiated)
  private var preload = DispatchWorkItem {}
  private var pending = 0
  private(set) var mainRasters = 0
  private var observer: NSObjectProtocol?
  private let cost = 24 * 1024 * 1024

  init() {
    cache.totalCostLimit = cost
    observer = NotificationCenter.default.addObserver(
      forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.purge() }
  }

  deinit {
    if let observer { NotificationCenter.default.removeObserver(observer) }
    preload.cancel()
  }

  func cancelPreload() {
    preload.cancel()
    preload = DispatchWorkItem {}
    pending = 0
  }

  func purge() {
    cancelPreload()
    cache.removeAllObjects()
  }

  /// This preview has its own lane occupancy. It may skip speculative cache
  /// work, but it can never drop a message or reserve a presentation lane.
  func prepare(_ messages: [OverlayMessage], after time: Double, tracks: DanmakuTracks,
               size: CGSize, style: DanmakuStyle, scale: CGFloat) {
    guard size.width > 0, size.height > 0, pending < 512 else { return }
    let batch = Array(messages.lazy.filter { $0.time > time + 0.001 }.prefix(512 - pending))
    guard !batch.isEmpty else { return }
    let flag = preload
    pending += batch.count
    worker.async { [weak self] in
      var preview = tracks
      for msg in batch {
        guard !flag.isCancelled, let self else { return }
        autoreleasepool {
          _ = preview.place(msg, at: msg.time,
                            width: Double(self.image(msg, style: style, scale: scale)?.size.width ?? 0),
                            size: size, style: style)
        }
      }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.preload === flag else { return }
        self.pending -= batch.count
      }
    }
  }

  func image(_ message: OverlayMessage, style: DanmakuStyle, scale: CGFloat) -> UIImage? {
    let special = message.motion
    let fontSize = CGFloat(max(1, min(256, (special?["font"] as? NSNumber)?.doubleValue ?? style.font)))
    let stroke = CGFloat(special?["stroke"] as? Bool == false ? 0 : style.stroke)
    let prefix = message.count.map { "(\($0))" } ?? ""
    let key = "\(fontSize)/\(style.weight)/\(stroke)/\(message.color)/\(message.vip)/\(message.own)/\(scale)/\(prefix)/\(message.text)" as NSString
    if let image = cache.object(forKey: key) { return image }
    if Thread.isMainThread { mainRasters += 1 }
    let color = UIColor(piliARGB: message.color)
    let text = NSMutableAttributedString(string: prefix + message.text, attributes: [
      .font: UIFont.playerFont(fontSize, weight: style.weight), .foregroundColor: color
    ])
    if !prefix.isEmpty {
      text.addAttribute(.font, value: UIFont.playerFont(fontSize * 0.6, weight: style.weight),
                        range: NSRange(location: 0, length: prefix.utf16.count))
    }
    let padding: CGFloat = message.own ? 2 : 0
    let offset = CGPoint(x: stroke / 2 + padding, y: stroke / 2)
    let measured = text.size()
    let size = CGSize(width: ceil(measured.width + offset.x * 2), height: ceil(measured.height + stroke))
    guard scale > 0, size.width > 0, size.height > 0, size.width <= 8192, size.height <= 8192 else { return nil }
    let bytes = size.width * size.height * scale * scale * 4
    guard bytes.isFinite, bytes <= CGFloat(cost) else { return nil }
    let format = UIGraphicsImageRendererFormat()
    format.scale = scale
    format.opaque = false
    format.preferredRange = .standard
    let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
      let ctx = renderer.cgContext
      if stroke > 0 {
        let outline = NSMutableAttributedString(attributedString: text)
        outline.addAttributes([.strokeColor: UIColor.black, .strokeWidth: stroke * 100 / fontSize],
                              range: NSRange(location: 0, length: outline.length))
        outline.draw(at: offset)
        if message.vip {
          ctx.saveGState()
          ctx.setBlendMode(.sourceIn)
          let colors = [UIColor(piliARGB: 0xfff2509e).cgColor, UIColor(piliARGB: 0xff308bcd).cgColor]
          if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                       colors: colors as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
          }
          ctx.restoreGState()
        }
      }
      text.draw(at: offset)
      if message.own {
        ctx.setLineWidth(stroke)
        ctx.setStrokeColor(UIColor(piliARGB: 0xff4caf50).cgColor)
        ctx.stroke(CGRect(origin: .zero, size: size))
      }
    }
    cache.setObject(image, forKey: key, cost: Int(bytes))
    return image
  }
}
#endif
