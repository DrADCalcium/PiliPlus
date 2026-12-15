#if os(iOS)
import AVFoundation
import Flutter
import UIKit

/// UIKit mount for an `AVPlaybackSession`. It owns only the layer; the
/// session and its item lifetime stay in the shared media code.
final class AVPlayerHostView: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }
  var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

  private var readyObservation: NSKeyValueObservation?
  private(set) var boundSession: Int?
  var onReadyForDisplay: ((Int, Bool) -> Void)?
  var onWindowChanged: ((AVPlayerHostView) -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .black
    isUserInteractionEnabled = false
    playerLayer.videoGravity = .resizeAspect
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  func bind(_ session: AVPlaybackSession?) {
    readyObservation?.invalidate()
    readyObservation = nil
    playerLayer.player = session?.player
    boundSession = session?.id
    guard let session else { return }
    let id = session.id
    readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) {
      [weak self] layer, _ in
      let ready = layer.isReadyForDisplay
      DispatchQueue.main.async {
        guard let self, self.boundSession == id else { return }
        self.onReadyForDisplay?(id, ready)
      }
    }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    onWindowChanged?(self)
  }

  func setGravity(_ fit: String) {
    switch fit {
    case "fill": playerLayer.videoGravity = .resize
    case "cover": playerLayer.videoGravity = .resizeAspectFill
    default: playerLayer.videoGravity = .resizeAspect
    }
  }
}

final class AVPlayerPlatformView: NSObject, FlutterPlatformView {
  let host: AVPlayerHostView
  let viewId: Int64
  private let onDispose: (Int64) -> Void

  init(host: AVPlayerHostView, viewId: Int64, onDispose: @escaping (Int64) -> Void) {
    self.host = host
    self.viewId = viewId
    self.onDispose = onDispose
    super.init()
  }

  deinit { onDispose(viewId) }

  func view() -> UIView { host }
}
#endif
