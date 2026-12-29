import AVFoundation
import Flutter
import UIKit

/// AVFoundation reports supported formats for the current display. These
/// notifications never start a renderer or poll a video frame.
final class AVDisplay: NSObject, FlutterStreamHandler {
  private let methods: FlutterMethodChannel
  private let events: FlutterEventChannel
  private let playbackScreens: () -> [UIScreen]
  private var observers: [NSObjectProtocol] = []
  private var sink: FlutterEventSink?
  private weak var lastScreen: UIScreen?
  private var screenId = 0
  private var epoch = 0
  private var revision = 0
  private var active: Bool?
  private var scheduled = false
  private var previous: [String: Any]?
  private var lastSentRevision: Int?

  init(messenger: FlutterBinaryMessenger, playbackScreens: @escaping () -> [UIScreen]) {
    self.playbackScreens = playbackScreens
    methods = FlutterMethodChannel(name: "media_kit_hdr/surface", binaryMessenger: messenger)
    events = FlutterEventChannel(name: "media_kit_hdr/surface/events", binaryMessenger: messenger)
    super.init()
    methods.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      switch call.method {
      case "displayCapabilities": result(self.snapshot())
      case "eligibility": result(["eligible": AVPlayer.eligibleForHDRPlayback])
      default: result(FlutterMethodNotImplemented)
      }
    }
    events.setStreamHandler(self)
    let notifications: [Notification.Name] = [
      UIApplication.didEnterBackgroundNotification, UIApplication.willEnterForegroundNotification,
      UIApplication.willResignActiveNotification, UIApplication.didBecomeActiveNotification,
      UIApplication.protectedDataWillBecomeUnavailableNotification,
      UIApplication.protectedDataDidBecomeAvailableNotification,
      UIScene.didActivateNotification, UIScene.willDeactivateNotification,
      UIScene.willConnectNotification, UIScene.didDisconnectNotification,
      UIWindow.didBecomeKeyNotification, UIScreen.brightnessDidChangeNotification,
      UIScreen.didConnectNotification, UIScreen.didDisconnectNotification,
      UIScreen.modeDidChangeNotification, AVPlayer.eligibleForHDRPlaybackDidChangeNotification,
    ]
    for name in notifications {
      observers.append(NotificationCenter.default.addObserver(
        forName: name, object: nil, queue: .main
      ) { [weak self] note in
        guard let self else { return }
        if note.name == UIScreen.modeDidChangeNotification ||
            note.name == UIApplication.protectedDataWillBecomeUnavailableNotification {
          self.epoch += 1
        }
        self.scheduleRefresh()
      })
    }
  }

  deinit {
    for observer in observers { NotificationCenter.default.removeObserver(observer) }
  }

  private func screen() -> UIScreen? {
    var screens = playbackScreens()
    if screens.isEmpty {
      screens = UIApplication.shared.connectedScenes.compactMap { scene in
        guard let scene = scene as? UIWindowScene, scene.activationState == .foregroundActive,
              scene.windows.contains(where: { $0.isKeyWindow }) else { return nil }
        return scene.screen
      }
    }
    guard let first = screens.first, screens.allSatisfy({ $0 === first }) else { return nil }
    return first
  }

  private func snapshot() -> [String: Any] {
    let foreground = UIApplication.shared.applicationState == .active
    if foreground != active {
      active = foreground
      epoch += 1
    }
    let modes = AVPlayer.availableHDRModes
    var values: [String: Any] = [
      "osVersion": UIDevice.current.systemVersion, "active": foreground,
      "avPlayerEligible": AVPlayer.eligibleForHDRPlayback, "hdr10": modes.contains(.hdr10),
      "hlg": modes.contains(.hlg), "dolbyVision": modes.contains(.dolbyVision),
      "screenName": "Unknown",
    ]
    if foreground {
      let current = screen()
      if current !== lastScreen {
        lastScreen = current
        screenId += 1
        epoch += 1
      }
      if let current {
        values["screenId"] = screenId
        values["screenName"] = current === UIScreen.main ? "Built-in Display" : "External Display"
        if #available(iOS 16.0, *) {
          values["edrHeadroom"] = Double(current.currentEDRHeadroom)
          values["potentialHeadroom"] = Double(current.potentialEDRHeadroom)
        }
      }
    }
    values["displayEpoch"] = epoch
    if previous.map({ NSDictionary(dictionary: $0).isEqual(to: values) }) != true {
      previous = values
      revision += 1
    }
    values["revision"] = revision
    return values
  }

  /// Coalesce notifications for a single change of scene or key window.
  func scheduleRefresh() {
    guard !scheduled else { return }
    scheduled = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.scheduled = false
      guard let sink = self.sink else { return }
      let values = self.snapshot()
      guard self.lastSentRevision != self.revision else { return }
      self.lastSentRevision = self.revision
      sink(values)
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError? {
    sink = events
    events(snapshot())
    lastSentRevision = revision
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }
}
