#if os(iOS)
import UIKit
import ImageIO

/// Public artwork has a separate, credential-free budget. Images are only
/// decoded for visible rows and never at the resolution of the original.
private final class PlayerImageStore: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  static let shared = PlayerImageStore()
  private static let limit = 4 * 1024 * 1024
  private let cache = NSCache<NSString,UIImage>()
  private let lock = NSLock()
  private let queue = OperationQueue()
  private final class Pending {
    let edge: Int
    let key: NSString
    let completion: (UIImage) -> Void
    var bytes = Data()
    init(edge: Int, key: NSString, completion: @escaping (UIImage) -> Void) {
      self.edge = edge
      self.key = key
      self.completion = completion
    }
  }
  private var pending = [Int: Pending]()
  private lazy var session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 10
    config.timeoutIntervalForResource = 20
    config.httpMaximumConnectionsPerHost = 4
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    return URLSession(configuration: config, delegate: self, delegateQueue: queue)
  }()
  private override init() {
    super.init()
    queue.maxConcurrentOperationCount = 1
    queue.qualityOfService = .utility
    cache.totalCostLimit = 12 * 1024 * 1024
    cache.countLimit = 144
  }

  private func allowed(_ url: URL?) -> Bool {
    guard let url, url.scheme == "https", let host = url.host?.lowercased(),
          url.user == nil, url.password == nil, url.port == nil else { return false }
    return ["hdslb.com", "biliimg.com", "bilibili.com", "biligame.com"].contains {
      host == $0 || host.hasSuffix("." + $0)
    }
  }

  func load(_ raw: String, edge: Int, completion: @escaping (UIImage) -> Void) -> URLSessionDataTask? {
    let normalized = raw.hasPrefix("//") ? "https:" + raw : raw
    guard var parts = URLComponents(string: normalized), ["http","https"].contains(parts.scheme ?? "") else { return nil }
    parts.scheme = "https"
    guard let url = parts.url, allowed(url) else { return nil }
    let key = "\(edge):\(raw)" as NSString
    if let old = cache.object(forKey: key) { completion(old); return nil }
    let task = session.dataTask(with: url)
    lock.lock()
    pending[task.taskIdentifier] = Pending(edge: edge, key: key, completion: completion)
    lock.unlock()
    task.resume()
    return task
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
    completionHandler(allowed(request.url) ? request : nil)
  }
  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                  completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
    let valid = (response as? HTTPURLResponse)?.statusCode == 200 &&
      response.expectedContentLength <= Self.limit && allowed(response.url)
    completionHandler(valid ? .allow : .cancel)
  }
  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    lock.lock()
    let item = pending[dataTask.taskIdentifier]
    lock.unlock()
    guard let item, data.count <= Self.limit - item.bytes.count else { dataTask.cancel(); return }
    item.bytes.append(data)
  }
  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    lock.lock()
    let value = pending.removeValue(forKey: task.taskIdentifier)
    lock.unlock()
    guard error == nil, let value,
          let source = CGImageSourceCreateWithData(value.bytes as CFData, nil) else { return }
    let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                    kCGImageSourceThumbnailMaxPixelSize: value.edge,
                                    kCGImageSourceShouldCacheImmediately: true]
    guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return }
    let image = UIImage(cgImage: cg)
    cache.setObject(image, forKey: value.key, cost: cg.bytesPerRow * cg.height)
    DispatchQueue.main.async { value.completion(image) }
  }
}

final class PlayerImage: UIImageView {
  private var task: URLSessionDataTask?
  private var revision = 0
  deinit { task?.cancel() }

  func clear() {
    revision &+= 1
    task?.cancel()
    task = nil
    image = nil
  }

  func show(_ url: String, edge: Int = 480, loaded: (() -> Void)? = nil) {
    clear()
    let ticket = revision
    task = PlayerImageStore.shared.load(url, edge: edge) { [weak self] image in
      guard let self, ticket == self.revision else { return }
      self.image = image
      loaded?()
    }
  }
}
#endif
