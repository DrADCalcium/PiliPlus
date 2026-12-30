import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

struct DashRequest {
  let name: String
  let head: Bool
  let range: String?

  init(header: String, token: String, port: Int) throws {
    let lines = header.components(separatedBy: "\r\n")
    let first = lines[0].components(separatedBy: " ")
    let prefix = "/\(token)/"
    guard first.count == 3, ["GET", "HEAD"].contains(first[0]), first[1].hasPrefix(prefix),
          first[2] == "HTTP/1.1" || first[2] == "HTTP/1.0" else { throw DashError.requestInvalid }
    var headers = [String: String]()
    for line in lines.dropFirst() {
      if line.isEmpty { break }
      guard let colon = line.firstIndex(of: ":") else { throw DashError.requestInvalid }
      let key = line[..<colon].lowercased()
      guard !key.isEmpty, headers[key] == nil,
            !key.contains(where: { $0.isWhitespace }) else { throw DashError.requestInvalid }
      headers[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }
    guard headers["host"] == "127.0.0.1:\(port)", headers["transfer-encoding"] == nil,
          headers["content-length"] == nil || headers["content-length"] == "0"
    else { throw DashError.requestInvalid }
    head = first[0] == "HEAD"
    name = String(first[1].dropFirst(prefix.count))
    range = headers["range"]
  }

  func bounds(_ length: Int) throws -> Range<Int> {
    guard length > 0 else { throw DashError.requestInvalid }
    guard let range else { return 0..<length }
    guard range.hasPrefix("bytes=") else { throw DashError.requestInvalid }
    let parts = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
    guard parts.count == 2, parts.allSatisfy({ $0.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } })
    else { throw DashError.requestInvalid }
    if parts[0].isEmpty {
      guard let amount = Int(parts[1]), amount > 0 else { throw DashError.requestInvalid }
      return max(0, length - amount)..<length
    }
    guard let start = Int(parts[0]), start < length else { throw DashError.requestInvalid }
    if parts[1].isEmpty { return start..<length }
    guard let end = Int(parts[1]), end >= start else { throw DashError.requestInvalid }
    return start..<(min(end, length - 1) + 1)
  }
}

enum DashResource {
  case fixed(Data, String)
  case segment(DashMedia, Int)

  var length: Int {
    switch self {
    case .fixed(let bytes, _): return bytes.count
    case .segment(let track, let id): return track.index.fragments[id].length
    }
  }

  var mime: String {
    if case .fixed(_, let type) = self { return type }
    return "video/iso.segment"
  }

  func data(offset: Int, end: Int, initial: Bool) async throws -> Data {
    switch self {
    case .fixed(let bytes, _):
      if offset == 0 && end == bytes.count { return bytes }
      return bytes.subdata(in: offset..<end)
    case .segment(let media, let number):
      return try await media.bytes(number, offset: offset, end: end, initial: initial)
    }
  }
}

private enum Loopback {
  static func open() throws -> (Int32, Int) {
    #if canImport(Darwin)
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    #else
    let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
    #endif
    guard fd >= 0 else { throw DashError.localServer }
    var address = sockaddr_in()
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    #if canImport(Darwin)
    address.sin_len = UInt8(length)
    #endif
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let success = withUnsafeMutablePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        bind(fd, $0, length) == 0 && getsockname(fd, $0, &length) == 0
      }
    }
    guard success, listen(fd, 8) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
      close(fd)
      throw DashError.localServer
    }
    return (fd, Int(UInt16(bigEndian: address.sin_port)))
  }

  static func configure(_ client: Int32) -> Bool {
    var timeout = timeval(tv_sec: 5, tv_usec: 0)
    let size = socklen_t(MemoryLayout<timeval>.size)
    #if canImport(Darwin)
    var yes: Int32 = 1
    guard setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4) == 0 else { return false }
    #endif
    return fcntl(client, F_SETFL, 0) == 0 &&
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, size) == 0 &&
        setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, size) == 0
  }

  /// Keep blocking socket calls off the Swift cooperative pool. Only eight
  /// clients can own a descriptor or an outstanding read at the same time.
  static func io<T>(_ operation: @escaping () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        continuation.resume(with: Result { try operation() })
      }
    }
  }

  static func header(_ client: Int32) async throws -> String {
    try await io {
      var buffer = [UInt8](repeating: 0, count: 4096)
      var data = Data()
      let marker = Data([13, 10, 13, 10])
      let until = ProcessInfo.processInfo.systemUptime + 5
      while data.count < 16 * 1024 && ProcessInfo.processInfo.systemUptime < until {
        let count = recv(client, &buffer, buffer.count, 0)
        guard count > 0 else { throw DashError.cancelled }
        data.append(contentsOf: buffer.prefix(count))
        if let end = data.range(of: marker), end.upperBound <= 16 * 1024,
           let header = String(data: data[..<end.upperBound], encoding: .ascii) { return header }
      }
      throw DashError.requestInvalid
    }
  }

  // AVPlayer can abandon an in-flight prefetch without an explicit seek.
  // Probe only on the error path, without consuming bytes or blocking.
  static func disconnected(_ client: Int32) -> Bool {
    var byte: UInt8 = 0
    while true {
      let count = recv(client, &byte, 1, Int32(MSG_PEEK | MSG_DONTWAIT))
      if count >= 0 { return count == 0 }
      if errno != EINTR { return errno != EAGAIN && errno != EWOULDBLOCK }
    }
  }

  static func write(_ client: Int32, _ data: Data) async throws {
    try await io {
      try data.withUnsafeBytes { bytes in
        guard let base = bytes.baseAddress else { return }
        var offset = 0
        while offset < bytes.count {
          #if canImport(Darwin)
          let count = send(client, base + offset, bytes.count - offset, 0)
          #else
          let count = send(client, base + offset, bytes.count - offset, Int32(MSG_NOSIGNAL))
          #endif
          if count < 0 && errno == EINTR { continue }
          guard count > 0 else { throw DashError.cancelled }
          offset += count
        }
      }
    }
  }
}

/// One HTTP request can fail while the AVPlayerItem continues to play.
/// Carry only the track and zero-based segment number across the channel.
struct DashRequestFailure {
  let error: DashError
  let segment: (video: Bool, number: Int)?
}

/// A private, single-session HTTP/1.1 server. Closing the lease revokes the
/// random path, shuts down active sockets and cancels outstanding CDN work.
final class DashServer: @unchecked Sendable {
  let port: Int
  private let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
  private let resources: [String: DashResource]
  private let listener: DispatchSourceRead
  private let queue = DispatchQueue(label: "piliplus.dash.loopback")
  private let failure: (DashRequestFailure) -> Void
  private var clients = [Int32: Task<Void, Never>]()
  private var stopped = false
  var manifest: String { "http://127.0.0.1:\(port)/\(token)/master.m3u8" }

  init(resources: [String: DashResource], failure: @escaping (DashRequestFailure) -> Void) throws {
    let (fd, port) = try Loopback.open()
    self.port = port
    self.resources = resources
    self.failure = failure
    listener = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
    listener.setCancelHandler { close(fd) }
    listener.setEventHandler { [weak self] in self?.acceptClients(fd) }
    listener.resume()
  }

  deinit { listener.cancel() }

  private func acceptClients(_ fd: Int32) {
    while !stopped {
      let client = accept(fd, nil, nil)
      if client < 0 { return }
      guard clients.count < 8, Loopback.configure(client) else {
        close(client)
        continue
      }
      clients[client] = Task { [self] in
        await respond(client)
        queue.async { [self] in
          clients[client] = nil
          close(client)
        }
      }
    }
  }

  func cancel(closing: Bool) {
    queue.sync {
      if closing {
        stopped = true
        listener.cancel()
      }
      for (fd, task) in clients {
        task.cancel()
        _ = shutdown(fd, Int32(SHUT_RDWR))
      }
    }
  }

  private func respond(_ client: Int32) async {
    @discardableResult
    func reject(_ status: String, _ extra: String = "") async -> Bool {
      let lines = "HTTP/1.1 \(status)\r\n\(extra)Connection: close\r\nContent-Length: 0\r\n\r\n"
      do {
        try await Loopback.write(client, Data(lines.utf8))
        return true
      } catch { return false }
    }
    var started = false
    var segment: (video: Bool, number: Int)?
    do {
      let header = try await Loopback.header(client)
      let request = try DashRequest(header: header, token: token, port: port)
      guard let resource = resources[request.name] else {
        await reject("404 Not Found")
        return
      }
      if case .segment(let media, let number) = resource {
        segment = (media.index.isVideo, number)
      }
      let length = resource.length
      guard let span = try? request.bounds(length) else {
        await reject("416 Range Not Satisfiable", "Content-Range: bytes */\(length)\r\n")
        return
      }
      var response = "HTTP/1.1 "
      if request.range != nil {
        response += "206 Partial Content\r\nContent-Range: bytes \(span.lowerBound)-\(span.upperBound - 1)/\(length)\r\n"
      } else {
        response += "200 OK\r\n"
      }
      response += "Content-Type: \(resource.mime)\r\nAccept-Ranges: bytes\r\n"
      response += "Content-Length: \(span.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
      var cursor = span.lowerBound
      while cursor < span.upperBound {
        try Task.checkCancellation()
        let bytes = request.head ? Data() : try await resource.data(
          offset: cursor, end: span.upperBound, initial: !started)
        try Task.checkCancellation()
        if !started {
          try await Loopback.write(client, Data(response.utf8))
          started = true
        }
        if request.head { break }
        guard !bytes.isEmpty else { throw DashError.contentMismatch }
        try await Loopback.write(client, bytes)
        cursor += bytes.count
      }
    } catch {
      guard !Task.isCancelled, !(error is CancellationError) else { return }
      let kind = error as? DashError ?? .localServer
      switch kind {
      case .requestInvalid: await reject("400 Bad Request")
      case .cancelled, .closed: break
      case .limit:
        if !started { await reject("503 Service Unavailable") }
      default:
        let abandoned = Loopback.disconnected(client)
        if !started, !(await reject("502 Bad Gateway")) { return }
        guard !abandoned, !Task.isCancelled else { return }
        failure(DashRequestFailure(error: kind, segment: segment))
      }
    }
  }
}
