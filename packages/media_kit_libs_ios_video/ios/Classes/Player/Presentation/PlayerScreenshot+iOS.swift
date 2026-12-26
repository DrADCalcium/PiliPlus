#if os(iOS)
import CoreVideo
import Flutter
import ImageIO
import UIKit

/// Retain the selected frame only until encoding completes. The PNG stays on
/// the native side until the user confirms, even on a long-lived preview.
final class PlayerScreenshot: PlayerModal {
  private let thumbnail = UIImageView()
  private var png: Data?
  private var completion: FlutterResult?
  var ready: Bool { png != nil && completion != nil }

  init(border: UIColor, completion: @escaping FlutterResult) {
    self.completion = completion
    super.init(frame: .zero)
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    backgroundColor = UIColor.black.withAlphaComponent(0.54)
    thumbnail.layer.borderColor = border.cgColor
    thumbnail.layer.borderWidth = 5
    thumbnail.contentMode = .scaleAspectFit
    thumbnail.backgroundColor = border
    addSubview(thumbnail)
    addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
    isAccessibilityElement = true
    accessibilityTraits = .button
    accessibilityLabel = "保存截图"
    accessibilityViewIsModal = true
  }
  required init?(coder: NSCoder) { nil }

  func present(_ pixel: CVPixelBuffer, in host: UIWindow) {
    let limit = max(1, Int(350 * host.screen.scale))
    DispatchQueue.global(qos: .userInitiated).async { [weak self, weak host] in
      let png = SdrDisplay.encode(pixel)
      let image = png.flatMap { data -> CGImage? in
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: limit
        ] as CFDictionary)
      }
      DispatchQueue.main.async {
        guard let self, self.completion != nil else { return }
        guard let host, let image, let png else { return self.finish(nil) }
        self.png = png
        self.thumbnail.image = UIImage(cgImage: image)
        self.frame = host.bounds
        host.addSubview(self)
        self.setNeedsLayout()
        self.enter(.dialog)
        self.becomeFirstResponder()
        UIAccessibility.post(notification: .screenChanged, argument: self)
      }
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let size = thumbnail.image?.size else { return }
    let width = min(350, bounds.width / 3)
    let height = min(bounds.height, max(0, width - 10) * size.height / max(1, size.width) + 10)
    thumbnail.frame = CGRect(x: bounds.maxX - width - 12, y: bounds.midY - height / 2,
                             width: width, height: height)
  }

  override var canBecomeFirstResponder: Bool { true }
  override var keyCommands: [UIKeyCommand]? {
    [UIKeyCommand(input: "s", modifierFlags: [], action: #selector(save)),
     UIKeyCommand(input: "\r", modifierFlags: [], action: #selector(save)),
     UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(cancel))]
  }

  override func accessibilityActivate() -> Bool { save(); return true }
  @objc private func tap(_ recognizer: UITapGestureRecognizer) {
    if thumbnail.frame.contains(recognizer.location(in: self)) { save() } else { cancel() }
  }
  @objc private func save() { finish(png) }
  override func cancel() { finish(Data()) }

  private func finish(_ value: Data?) {
    guard let callback = completion else { return }
    resignFirstResponder()
    leave { [weak self] in
      self?.completion = nil
      self?.png = nil
      self?.thumbnail.image = nil
      self?.removeFromSuperview()
      callback(value.map { FlutterStandardTypedData(bytes: $0) })
    }
  }
}
#endif
