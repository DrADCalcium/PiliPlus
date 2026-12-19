import Foundation
import CoreFoundation

/// Only touched on the platform thread. The handle selects an engine instance,
/// the (sessionId, generation) pair identifies the logical owner of that handle.
final class PlayerWire {
  static let version = 2

  struct Command {
    let handle: Int
    let sessionId: Int
    let generation: Int
    let sequence: Int
    let method: String
    let arguments: [String: Any]

    init?(_ raw: [String: Any]) {
      func positive(_ key: String) -> Int? {
        guard let number = raw[key] as? NSNumber,
          CFGetTypeID(number) != CFBooleanGetTypeID(),
          let value = number as? Int, value > 0 else { return nil }
        return value
      }
      guard positive("protocolVersion") == PlayerWire.version,
        let handle = positive("session"), let owner = positive("sessionId"),
        let epoch = positive("generation"), let seq = positive("seq"),
        positive("requestId") == seq, let name = raw["method"] as? String,
        !name.isEmpty, let args = raw["args"] as? [String: Any]
      else { return nil }
      self.handle = handle
      sessionId = owner
      generation = epoch
      sequence = seq
      method = name
      arguments = args
    }

    func reply(_ value: Any?) -> [String: Any] {
      ["protocolVersion": PlayerWire.version, "session": handle, "sessionId": sessionId,
       "generation": generation, "seq": sequence, "requestId": sequence,
       "value": value ?? NSNull()]
    }
  }

  let handle: Int
  let sessionId: Int
  let generation: Int
  private var lastCommand = 0
  private var eventSequence = 0
  private var closed = false
  private var latest: [String: [String: Any]] = [:]

  init?(_ command: Command) {
    guard command.method == "open", command.sequence == 1 else { return nil }
    handle = command.handle
    sessionId = command.sessionId
    generation = command.generation
    lastCommand = command.sequence
  }

  func accept(_ command: Command) -> Bool {
    guard !closed, command.handle == handle, command.sessionId == sessionId,
      command.generation == generation, command.method != "open",
      command.sequence > lastCommand else { return false }
    lastCommand = command.sequence
    if command.method == "release" {
      closed = true
      latest.removeAll()
    }
    return true
  }

  private static let stateEvents = [
    "ready", "duration", "size", "tracks", "layer", "buffer", "position", "playing",
    "buffering", "pip", "error",
  ]

  func event(_ raw: [String: Any]) -> [String: Any]? {
    guard !closed, raw["session"] as? Int == handle, let name = raw["event"] as? String
    else { return nil }
    // Replay state only, never completion, a business action or a PiP restore request.
    if Self.stateEvents.contains(name) { latest[name] = raw }
    var event = raw
    eventSequence += 1
    event["protocolVersion"] = Self.version
    event["sessionId"] = sessionId
    event["generation"] = generation
    event["seq"] = eventSequence
    return event
  }

  func snapshot() -> [[String: Any]] {
    Self.stateEvents.compactMap { key in latest[key].flatMap { event($0) } }
  }
}
