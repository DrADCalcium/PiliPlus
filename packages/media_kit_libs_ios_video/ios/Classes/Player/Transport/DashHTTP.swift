import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct DashEndpoint: Hashable {
  let url: URL
  let headers: [String: String]

  init(address: String, headers: [String: String]) throws {
    guard let url = URL(string: address), url.scheme == "https",
          url.user == nil, url.password == nil, url.fragment == nil,
          let host = url.host?.lowercased(), (1...65535).contains(url.port ?? 443),
          ["bilibili.com", "bilivideo.com", "bilivideo.cn"].contains(where: {
            host == $0 || host.hasSuffix("." + $0)
          }) || ((host.hasPrefix("upos-") || host.hasPrefix("proxy-")) &&
                 host.hasSuffix(".akamaized.net")),
          headers.allSatisfy({ key, value in
            ["user-agent", "referer"].contains(key.lowercased()) &&
              value.utf8.count < 4096 && !value.utf8.contains(where: { $0 < 32 || $0 == 127 })
          })
    else { throw DashError.requestInvalid }
    self.url = url
    self.headers = headers
  }
}

struct DashReply {
  let data: Data
  let total: Int

  static func validate(_ response: HTTPURLResponse, range: Range<Int>) throws -> Int {
    guard response.statusCode == 206 else {
      if response.statusCode == 200 { throw DashError.invalidResponse }
      throw DashError.upstreamStatus(response.statusCode)
    }
    let prefix = "bytes \(range.lowerBound)-\(range.upperBound - 1)/"
    guard let raw = response.value(forHTTPHeaderField: "Content-Range"),
          raw.hasPrefix(prefix), let total = Int(raw.dropFirst(prefix.count)),
          total >= range.upperBound else { throw DashError.mismatch(.range) }
    guard response.expectedContentLength < 0 || response.expectedContentLength == Int64(range.count),
          (response.value(forHTTPHeaderField: "Content-Encoding") ?? "identity").lowercased() == "identity",
          !(response.mimeType ?? "").hasPrefix("text/"), response.mimeType != "application/json"
    else { throw DashError.invalidResponse }
    return total
  }
}

/// A response is bounded before accepting its body, including chunked bodies.
/// Do not use URLSession.data(for:) here. A CDN ignoring Range could otherwise
/// materialize the whole 4K file before a status check.
final class DashHTTP: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  private final class Pending {
    let range: Range<Int>
    let continuation: CheckedContinuation<DashReply, Error>
    var data = Data()
    var total: Int?
    var error: DashError?

    init(_ range: Range<Int>, _ continuation: CheckedContinuation<DashReply, Error>) {
      self.range = range
      self.continuation = continuation
    }
  }

  private let lock = NSLock()
  private var pending: [Int: Pending] = [:]
  private var closed = false
  private var session: URLSession!

  override init() {
    super.init()
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.httpShouldSetCookies = false
    config.httpMaximumConnectionsPerHost = 4
    config.timeoutIntervalForRequest = 5
    config.timeoutIntervalForResource = 12
    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 1
    session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
  }

  private final class Request: @unchecked Sendable {
    // Access is serialized by the owning DashHTTP.lock, including onCancel.
    var task: URLSessionDataTask?
  }

  func read(_ endpoint: DashEndpoint, _ range: Range<Int>) async throws -> DashReply {
    guard !range.isEmpty, range.lowerBound >= 0, range.count <= 5 * 1024 * 1024 else {
      throw DashError.limit
    }
    var request = URLRequest(url: endpoint.url)
    request.allHTTPHeaderFields = endpoint.headers
    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
    let owner = Request()
    return try await withTaskCancellationHandler(operation: {
      try await withCheckedThrowingContinuation { continuation in
        lock.lock()
        if closed || Task.isCancelled {
          lock.unlock()
          continuation.resume(throwing: DashError.cancelled)
        } else {
          let task = session.dataTask(with: request)
          owner.task = task
          pending[task.taskIdentifier] = Pending(range, continuation)
          lock.unlock()
          task.resume()
        }
      }
    }, onCancel: {
      self.lock.lock()
      let task = owner.task
      self.lock.unlock()
      task?.cancel()
    })
  }

  func close() {
    lock.lock()
    if closed { lock.unlock(); return }
    closed = true
    let operations = Array(pending.values)
    pending.removeAll()
    lock.unlock()
    session.invalidateAndCancel()
    for op in operations { op.continuation.resume(throwing: DashError.closed) }
  }

  private func operation(_ id: Int) -> Pending? {
    lock.lock()
    defer { lock.unlock() }
    return pending[id]
  }

  func urlSession(_ session: URLSession, task: URLSessionTask,
                  willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                  completionHandler: @escaping (URLRequest?) -> Void) {
    // Only the original, individually authorized URLs may receive a request.
    // The caller tries the next registered CDN on a redirect.
    completionHandler(nil)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                  completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
    guard let op = operation(dataTask.taskIdentifier), let http = response as? HTTPURLResponse
    else { return completionHandler(.cancel) }
    do {
      op.total = try DashReply.validate(http, range: op.range)
      completionHandler(.allow)
    } catch {
      op.error = error as? DashError ?? .invalidResponse
      completionHandler(.cancel)
    }
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    guard let op = operation(dataTask.taskIdentifier) else { return }
    guard op.total != nil, data.count <= op.range.count - op.data.count else {
      op.error = .mismatch(.range)
      dataTask.cancel()
      return
    }
    op.data.append(data)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    lock.lock()
    let op = pending.removeValue(forKey: task.taskIdentifier)
    lock.unlock()
    guard let op else { return }
    if let reason = op.error {
      op.continuation.resume(throwing: reason)
    } else if let error {
      let code = (error as NSError).code
      let failure: DashError = code == NSURLErrorTimedOut ? .upstreamTimeout :
          (code == NSURLErrorCancelled ? .cancelled : .upstreamUnavailable)
      op.continuation.resume(throwing: failure)
    } else if let total = op.total, op.data.count == op.range.count {
      op.continuation.resume(returning: DashReply(data: op.data, total: total))
    } else {
      // An incomplete transfer can be retried. It is not proof of a bad index.
      op.continuation.resume(throwing: DashError.upstreamUnavailable)
    }
  }
}
