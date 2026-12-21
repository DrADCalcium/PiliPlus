#if os(iOS)
import Flutter
import ImageIO
import UIKit

/// The non-autoplay page has no engine. Only the controls and current
/// artwork exist until the user explicitly starts playback.
final class PlayerPoster: UIView {
  private let play = UIButton(type: .custom)
  private let cover = UIImageView()
  private let placeholder = UIImageView()
  private let artwork = UIImageView()
  private let back, home: PlayerButton
  let more: PlayerButton
  private let action: (String, String) -> Void
  private var revision = 0

  init(_ options: PlayerMap, action: @escaping (String, String) -> Void) {
    self.action = action
    back = PlayerButton(options["back"] as? PlayerMap ?? [:], action: action)
    home = PlayerButton(options["home"] as? PlayerMap ?? [:], action: action)
    more = PlayerButton(options["menu"] as? PlayerMap ?? [:], action: action)
    super.init(frame: .zero)
    backgroundColor = .black
    clipsToBounds = true
    play.accessibilityIdentifier = "player.start"
    play.accessibilityLabel = "播放"
    play.addTarget(self, action: #selector(start), for: .touchUpInside)
    addSubview(play)
    cover.clipsToBounds = true
    cover.contentMode = .scaleAspectFill
    play.addSubview(cover)
    let file = "assets/images/loading.png"
    let roots = [Bundle.main.privateFrameworksURL?.appendingPathComponent("App.framework/flutter_assets"),
                 Bundle.main.resourceURL?.appendingPathComponent("flutter_assets")]
    for root in roots.compactMap({ $0 }) {
      if let image = UIImage(contentsOfFile: root.appendingPathComponent(file).path) {
        placeholder.image = image
        break
      }
    }
    placeholder.contentMode = .center
    play.addSubview(placeholder)
    artwork.contentMode = .scaleAspectFit
    play.addSubview(artwork)
    for button in [back, home, more] {
      button.caption.layer.shadowColor = UIColor.black.cgColor
      button.caption.layer.shadowOpacity = 1
      button.caption.layer.shadowRadius = 1.5
      button.caption.layer.shadowOffset = .zero
      addSubview(button)
    }
  }

  required init?(coder: NSCoder) { nil }
  @objc private func start() { action("posterPlay", "tap") }

  func icon(_ values: PlayerMap) {
    if let bytes = values["data"] as? FlutterStandardTypedData {
      artwork.image = UIImage(data: bytes.data, scale: 3)
    }
  }

  func show(_ values: PlayerMap) {
    revision &+= 1
    let ticket = revision
    cover.image = nil
    placeholder.isHidden = false
    guard let data = (values["data"] as? FlutterStandardTypedData)?.data, !data.isEmpty else { return }
    let edge = min(4096, max(720, values["edge"] as? Int ?? 1080))
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return }
      let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: edge,
                                     kCGImageSourceShouldCacheImmediately: true]
      guard let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return }
      DispatchQueue.main.async {
        guard let self, self.revision == ticket else { return }
        self.cover.alpha = 0
        self.cover.image = UIImage(cgImage: bitmap)
        UIView.animate(withDuration: 0.12) {
          self.cover.alpha = 1
          self.placeholder.isHidden = true
        }
      }
    }
  }

  var ready: Bool { artwork.image != nil && cover.image != nil }

  override func layoutSubviews() {
    super.layoutSubviews()
    play.frame = bounds
    cover.frame = bounds
    placeholder.frame = bounds
    artwork.frame = CGRect(x: bounds.maxX - 72, y: bounds.maxY - 70, width: 60, height: 60)
    back.frame = CGRect(x: 0, y: 11, width: 42, height: 34)
    home.frame = CGRect(x: 42, y: 11, width: 42, height: 34)
    more.frame = CGRect(x: bounds.maxX - 48, y: 4, width: 48, height: 48)
  }
}
#endif
