import Foundation

@main
enum HeadphonePolicyChecks {
    static func main() {
        var count = 0
        func check(_ good: Bool, _ message: String) {
            precondition(good, message)
            count += 1
        }
        var policy = HeadphonePolicy()
        let buds = HeadphonePolicy.Output.bluetooth(id: "one", name: "Studio")
        let speaker = HeadphonePolicy.Output.bluetooth(id: "two", name: "Studio")
        check(policy.inspect([]) == .blocked, "No route")
        check(policy.inspect([.headphones]) == .ready, "Wired")
        check(policy.inspect([.headphones, .other]) == .blocked, "Mixed with speaker")
        check(policy.inspect([.other]) == .blocked, "Unsupported")
        check(policy.inspect([.bluetooth(id: "", name: "Unknown")]) == .blocked, "Missing ID")
        check(policy.inspect([.bluetooth(id: "one", name: "  ")]) == .blocked, "Missing name")
        check(policy.inspect([buds, speaker]) == .blocked, "Multiple Bluetooth outputs")
        check(policy.inspect([buds, .headphones]) == .blocked, "Wired and Bluetooth")
        guard case let .ask(first) = policy.inspect([buds]) else { fatalError("Expected confirmation") }
        check(first.name == "Studio", "Show route name")
        policy.confirm(first, current: [speaker])
        check(policy.access != .ready, "Switched while confirming")
        guard case let .ask(second) = policy.inspect([buds]) else { fatalError("Expected new prompt") }
        check(first != second, "Reconnect invalidates old request")
        policy.confirm(second, current: [buds])
        check(policy.inspect([buds]) == .ready, "Category-only update preserves approval")
        check(policy.inspect([speaker]) != .ready, "Identical name, different UID")
        guard case let .ask(third) = policy.inspect([buds]) else { fatalError("Expected confirmation") }
        policy.confirm(third, current: [buds])
        check(policy.inspect([buds], disconnected: true) != .ready, "Same UID after disconnect")
        policy.confirm(third, current: [buds])
        check(policy.access != .ready, "Stale approval after reconnection")
        check(policy.inspect([.other, buds]) == .blocked, "Mixed output fails closed")
        print("PASS \(count) headphone policy checks")
    }
}
