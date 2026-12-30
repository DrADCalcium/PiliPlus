#if os(iOS)
import Flutter
import UIKit

/// Only registration, cancellation and source renewal use the messenger.
/// The server has no dependency on an active Flutter frame clock.
final class NativeDashPlugin {
  private let channel: FlutterMethodChannel
  private var leases = [Int: DashLease]()
  private var opening = Set<Int>()
  private var warning: NSObjectProtocol?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "piliplus/native-dash", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(FlutterMethodNotImplemented) }
      self.handle(call, result: result)
    }
    warning = NotificationCenter.default.addObserver(
      forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
    ) { [weak self] _ in
      guard let self else { return }
      for lease in self.leases.values { lease.trim() }
    }
  }

  deinit {
    if let warning { NotificationCenter.default.removeObserver(warning) }
    for lease in leases.values { lease.close() }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard var input = call.arguments as? [String: Any], let id = input["id"] as? Int, id > 0
    else { return result(nil) }
    switch call.method {
    case "open":
      guard leases[id] == nil, opening.insert(id).inserted else { return result(nil) }
      for name in ["video", "audio"] {
        if var track = input[name] as? [String: Any] {
          for field in ["original", "initialization", "index"] {
            track[field] = (track[field] as? FlutterStandardTypedData)?.data
          }
          input[name] = track
        }
      }
      let args = input
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        let lease = try? DashLease(args, renew: { [weak self] video in
          guard let self else { throw DashError.closed }
          return try await self.renew(id, video: video)
        }, failure: { [weak self] failure in
          DispatchQueue.main.async {
            guard let self, self.leases[id] != nil else { return }
            var args: [String: Any] = ["id": id, "kind": failure.error.kind]
            if case .upstreamStatus(let status) = failure.error { args["status"] = status }
            if case .mismatch(let check) = failure.error { args["check"] = check.rawValue }
            if let segment = failure.segment {
              args["video"] = segment.video
              args["segment"] = segment.number
            }
            self.channel.invokeMethod("failure", arguments: args)
          }
        })
        DispatchQueue.main.async { [weak self] in
          guard let self, self.opening.remove(id) != nil, let lease else {
            lease?.close()
            return result(nil)
          }
          self.leases[id] = lease
          result(lease.manifest)
        }
      }
    case "seek":
      guard let lease = leases[id] else { return result(nil) }
      Task {
        await lease.seek()
        DispatchQueue.main.async { result(nil) }
      }
    case "close":
      opening.remove(id)
      leases.removeValue(forKey: id)?.close()
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func renew(_ id: Int, video: Bool) async throws -> [DashEndpoint] {
    try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.main.async { [weak self] in
        guard let self, self.leases[id] != nil else {
          continuation.resume(throwing: DashError.closed)
          return
        }
        // Both the method reply and the watchdog run on the main queue.
        var waiting = true
        self.channel.invokeMethod("renew", arguments: ["id": id, "video": video]) { [weak self] raw in
          guard waiting else { return }
          waiting = false
          if self?.leases[id] != nil, let urls = try? DashLease.endpoints(raw) {
            continuation.resume(returning: urls)
          } else {
            continuation.resume(throwing: DashError.renewalFailed)
          }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
          guard waiting else { return }
          waiting = false
          continuation.resume(throwing: DashError.upstreamTimeout)
        }
      }
    }
  }
}
#endif
