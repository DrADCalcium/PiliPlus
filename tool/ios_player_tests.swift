import Foundation

@main
struct PlayerTests {
  static func main() throws {
    try testWire()
    print("Native player tests passed")
  }

  static func testWire() throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: "test/fixtures/ios/player_wire.json"))
    let vectors = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]
    var wire: PlayerWire?
    var opened = 0
    for vector in vectors {
      var raw = vector
      raw["protocolVersion"] = 2
      raw["sessionId"] = 7
      raw["session"] = 10
      raw["requestId"] = raw["seq"]
      raw["args"] = [:] as [String: Any]
      let cmd = PlayerWire.Command(raw)!
      let accepted: Bool
      if cmd.method == "open" {
        wire = PlayerWire(cmd)
        accepted = wire != nil
        opened += 1
      } else {
        accepted = wire!.accept(cmd)
      }
      precondition(accepted == (vector["accepted"] as! Bool))
      if accepted && cmd.method == "attach" {
        let event = wire!.event(["session": 10, "event": "layer", "readyForDisplay": true])
        precondition(event?["generation"] as? Int == 2)
        _ = wire!.event(["session": 10, "event": "completed"])
        precondition(wire!.snapshot().count == 1)
      }
      precondition(wire!.event(["session": 11, "event": "ready"]) == nil)
      precondition(cmd.reply(true)["requestId"] as? Int == cmd.sequence)
      raw["protocolVersion"] = 1
      precondition(PlayerWire.Command(raw) == nil)
    }
    precondition(opened == 1 && wire!.event(["session": 10, "event": "ready"]) == nil)
  }
}
