import Foundation

struct DashSourceIdentity {
  let total: Int
  let original: [(Range<Int>, Data)]

  init(total: Int, initialization: Data, initOffset: Int, sidx: Data, indexOffset: Int) throws {
    guard !initialization.isEmpty, initialization.count <= 4 << 20,
          !sidx.isEmpty, sidx.count <= 1 << 20, initOffset >= 0,
          indexOffset >= initialization.count, initOffset <= indexOffset - initialization.count,
          total >= sidx.count, indexOffset <= total - sidx.count else { throw DashError.resource }
    self.total = total
    let end = indexOffset + sidx.count
    if initOffset + initialization.count == indexOffset {
      original = [(initOffset..<end, initialization + sidx)]
    } else {
      original = [(initOffset..<(initOffset + initialization.count), initialization),
                  (indexOffset..<end, sidx)]
    }
  }
}

/// One actor per track. All ranges are half-open internally. No compressed
/// media data crosses a Flutter channel after the initial metadata probe.
actor DashMedia {
  typealias Read = (DashEndpoint, Range<Int>) async throws -> DashReply
  typealias Renew = () async throws -> [DashEndpoint]
  static let block = 1024 * 1024

  private struct Operation<T> {
    let id: Int
    let task: Task<T, Error>
  }

  nonisolated let index: DashIndex
  private let identity: DashSourceIdentity
  // A local track pins the inspected file descriptor for the entire lease.
  // All file reads are synchronous, bounded and actor-isolated off the UI thread.
  private let file: FileHandle?
  private let read: Read
  private let renew: Renew
  private var endpoints: [DashEndpoint]
  private var verified = Set<DashEndpoint>()
  private var validating: [DashEndpoint: Operation<Void>] = [:]
  private var pending: [Range<Int>: Operation<Data>] = [:]
  private var ticket = 0
  private var generation = 0
  private var revision = 0
  private var renewal: Operation<[DashEndpoint]>?
  private var cache: [(Range<Int>, Data)] = []
  private var closed = false

  init(index: DashIndex, identity: DashSourceIdentity, endpoints: [DashEndpoint],
       read: @escaping Read, renew: @escaping Renew, path: String? = nil) throws {
    guard let tail = index.fragments.last, tail.start + tail.length <= identity.total,
          endpoints.isEmpty == (path != nil) else { throw DashError.resource }
    if let path {
      guard path.hasPrefix("/"), !path.utf8.contains(0),
            let handle = FileHandle(forReadingAtPath: path) else { throw DashError.resource }
      do {
        guard try handle.seekToEnd() == UInt64(identity.total) else { throw DashError.contentMismatch }
        for (range, expected) in identity.original {
          try handle.seek(toOffset: UInt64(range.lowerBound))
          guard try handle.read(upToCount: range.count) == expected else { throw DashError.contentMismatch }
        }
      } catch {
        try? handle.close()
        throw DashError.contentMismatch
      }
      file = handle
    } else {
      file = nil
    }
    self.index = index
    self.identity = identity
    self.endpoints = endpoints
    self.read = read
    self.renew = renew
  }

  func cancel(closing: Bool) {
    if closing && !closed { closed = true; try? file?.close() }
    generation &+= 1
    for request in pending.values { request.task.cancel() }
    for request in validating.values { request.task.cancel() }
    pending.removeAll()
    validating.removeAll()
    renewal?.task.cancel()
    renewal = nil
    cache.removeAll()
    if closing { verified.removeAll(); endpoints.removeAll() }
  }

  func trim() { cache.removeAll() }

  private func check(_ epoch: Int) throws {
    guard !closed, !Task.isCancelled, generation == epoch else { throw DashError.cancelled }
  }

  private func confirm(_ source: DashEndpoint, epoch: Int) async throws {
    if verified.contains(source) { return }
    if let current = validating[source] {
      try await current.task.value
      try check(epoch)
      return
    }
    ticket &+= 1
    let op = Operation(id: ticket, task: Task { [read, identity] in
      for (range, bytes) in identity.original {
        try Task.checkCancellation()
        let reply = try await read(source, range)
        guard reply.total == identity.total, reply.data == bytes else {
          throw DashError.mismatch(.identity)
        }
      }
    })
    validating[source] = op
    defer { if validating[source]?.id == op.id { validating[source] = nil } }
    try await op.task.value
    try check(epoch)
    verified.insert(source)
  }

  private func refresh(_ known: Int, epoch: Int) async throws {
    guard revision == known else { return }
    if renewal == nil {
      ticket &+= 1
      renewal = Operation(id: ticket, task: Task { [renew] in try await renew() })
    }
    guard let op = renewal else { throw DashError.renewalFailed }
    defer { if renewal?.id == op.id { renewal = nil } }
    let next = try await op.task.value
    try check(epoch)
    guard !next.isEmpty else { throw DashError.renewalFailed }
    if revision == known {
      revision &+= 1
      endpoints = next
      verified.removeAll()
    }
  }

  private func fetch(_ range: Range<Int>, epoch: Int) async throws -> Data {
    if let file {
      try check(epoch)
      guard range.lowerBound >= 0, range.upperBound <= identity.total, range.count <= Self.block else {
        throw DashError.requestInvalid
      }
      do {
        try file.seek(toOffset: UInt64(range.lowerBound))
        guard let data = try file.read(upToCount: range.count), data.count == range.count else {
          throw DashError.contentMismatch
        }
        return data
      } catch { throw DashError.mismatch(.identity) }
    }
    var failure = DashError.upstreamUnavailable
    var attempts = 0
    for round in 0...1 {
      let known = revision
      var expired = false
      for endpoint in endpoints.prefix(round == 0 ? 5 : 6 - attempts) {
        try check(epoch)
        attempts += 1
        do {
          try await confirm(endpoint, epoch: epoch)
          let reply = try await read(endpoint, range)
          try check(epoch)
          guard reply.total == identity.total else { throw DashError.mismatch(.identity) }
          guard reply.data.count == range.count else { throw DashError.mismatch(.range) }
          if known == revision, let match = endpoints.firstIndex(of: endpoint), match != 0 {
            endpoints.swapAt(0, match)
          }
          return reply.data
        } catch {
          try check(epoch)
          failure = error as? DashError ?? .upstreamUnavailable
          if case .upstreamStatus(let code) = failure, [401,403,404,410].contains(code) {
            expired = true
          }
        }
      }
      if !expired || round == 1 { break }
      try await refresh(known, epoch: epoch)
    }
    throw failure
  }

  private func chunk(_ range: Range<Int>, epoch: Int) async throws -> Data {
    try check(epoch)
    if let hit = cache.first(where: { $0.0 == range }) { return hit.1 }
    if let other = pending[range] {
      let bytes = try await other.task.value
      try check(epoch)
      return bytes
    }
    guard pending.count < 8 else { throw DashError.limit }
    ticket &+= 1
    let op = Operation(id: ticket, task: Task { try await fetch(range, epoch: epoch) })
    pending[range] = op
    defer { if pending[range]?.id == op.id { pending[range] = nil } }
    let bytes = try await op.task.value
    try check(epoch)
    cache.insert((range, bytes), at: 0)
    if cache.count > 3 { cache.removeLast() }
    return bytes
  }

  /// Each request must validate the header first, even for a suffix range.
  /// Validation and the normal sequential first megabyte share a single read.
  func bytes(_ number: Int, offset: Int, end: Int, initial: Bool) async throws -> Data {
    guard index.fragments.indices.contains(number) else { throw DashError.requestInvalid }
    let entry = index.fragments[number]
    guard offset >= 0, offset < end, end <= entry.length else { throw DashError.requestInvalid }
    let epoch = generation
    let first = entry.start
    let limit = first + entry.length
    let address = first + offset / Self.block * Self.block
    if initial {
      let prefix = first..<(first + min(Self.block, entry.length))
      let head = try await chunk(prefix, epoch: epoch)
      do {
        try index.validate(head, fragment: entry)
      } catch let error as DashError {
        // Never serve a failed header from the block cache on a new request.
        try check(epoch)
        cache.removeAll { $0.0 == prefix }
        switch error {
        case .contentMismatch, .resource: throw DashError.mismatch(.layout)
        default: throw error
        }
      }
    }
    let range = address..<(address + min(Self.block, limit - address))
    let data = try await chunk(range, epoch: epoch)
    let from = first + offset - address
    let to = min(data.count, first + end - address)
    if from == 0 && to == data.count { return data }
    return data.subdata(in: from..<to)
  }
}
