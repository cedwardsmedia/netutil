import Foundation

/// What the Info tab shows about one network interface.
struct NetworkInterface: Identifiable, Equatable, Sendable {
    struct Counters: Equatable, Sendable {
        var sentPackets: UInt64 = 0
        var sendErrors: UInt64 = 0
        var receivedPackets: UInt64 = 0
        var receiveErrors: UInt64 = 0
        var collisions: UInt64 = 0
    }

    /// The BSD name, such as en0.
    var id: String
    /// The name shown in System Settings, such as Wi-Fi.
    var displayName: String?
    var hardwareAddress: String?
    var addresses: [String] = []
    var bitsPerSecond: UInt64 = 0
    var isActive = false
    var vendor: String?
    var model: String?
    var counters = Counters()

    var menuTitle: String {
        displayName.map { "\($0) (\(id))" } ?? id
    }

    var linkSpeedText: String {
        guard isActive else { return "0 Mbit/s" }
        // Virtual interfaces don't report a speed.
        guard bitsPerSecond > 0 else { return "—" }
        let megabits = Double(bitsPerSecond) / 1_000_000
        let (value, unit) = megabits >= 1000 ? (megabits / 1000, "Gbit/s") : (megabits, "Mbit/s")
        let rounded = (value * 10).rounded() / 10
        let number = rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        return "\(number) \(unit)"
    }

    /// Named hardware first, then the rest, each in numeric order (en2 before en10).
    static func menuOrder(_ first: NetworkInterface, _ second: NetworkInterface) -> Bool {
        if (first.displayName == nil) != (second.displayName == nil) { return first.displayName != nil }
        return first.id.compare(second.id, options: .numeric) == .orderedAscending
    }

    /// The interface to show first: one that's in use, if there is one.
    static func preferred(in interfaces: [NetworkInterface]) -> NetworkInterface? {
        interfaces.first { $0.isActive && $0.displayName != nil && !$0.addresses.isEmpty } ?? interfaces.first
    }
}
