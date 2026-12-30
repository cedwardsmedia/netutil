import CoreWLAN
import Darwin
import Foundation
import IOKit
import SystemConfiguration

/// Reads the state of every network interface on this Mac.
enum InterfaceScanner {
    static func scan() -> [NetworkInterface] {
        var interfaces = readAddresses()
        let statistics = readStatistics()
        let names = readDisplayNames()
        let store = SCDynamicStoreCreate(nil, "NetworkUtility" as CFString, nil, nil)
        let wifi = CWWiFiClient.shared().interfaces() ?? []

        for name in interfaces.keys {
            guard var interface = interfaces[name] else { continue }
            interface.displayName = names[name] ?? (name == "lo0" ? "Loopback" : nil)
            if let entry = statistics[name] {
                interface.counters = entry.counters
                interface.bitsPerSecond = entry.bitsPerSecond
            }
            if let link = linkIsActive(name, in: store) {
                interface.isActive = link
            }
            // Wi-Fi's speed changes constantly and isn't in the general statistics.
            if let rate = wifi.first(where: { $0.interfaceName == name })?.transmitRate(), rate > 0 {
                interface.bitsPerSecond = UInt64(rate * 1_000_000)
            }
            let hardware = readHardware(name)
            interface.vendor = hardware.vendor
            interface.model = hardware.model
            interfaces[name] = interface
        }
        return interfaces.values.sorted(by: NetworkInterface.menuOrder)
    }

    // MARK: - Addresses

    private static func readAddresses() -> [String: NetworkInterface] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [:] }
        defer { freeifaddrs(list) }

        var interfaces: [String: NetworkInterface] = [:]
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let name = String(cString: entry.pointee.ifa_name)
            var interface = interfaces[name] ?? NetworkInterface(id: name)
            let flags = Int32(bitPattern: entry.pointee.ifa_flags)
            interface.isActive = flags & IFF_UP != 0 && flags & IFF_RUNNING != 0

            if let address = entry.pointee.ifa_addr {
                switch Int32(address.pointee.sa_family) {
                case AF_LINK:
                    interface.hardwareAddress = hardwareAddress(address)
                case AF_INET, AF_INET6:
                    if let text = numericAddress(address) { interface.addresses.append(text) }
                default:
                    break
                }
            }
            interfaces[name] = interface
        }
        return interfaces
    }

    private static func numericAddress(_ address: UnsafeMutablePointer<sockaddr>) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let result = getnameinfo(address, socklen_t(address.pointee.sa_len),
                                 &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST)
        return result == 0 ? String(cString: buffer) : nil
    }

    private static func hardwareAddress(_ address: UnsafeMutablePointer<sockaddr>) -> String? {
        let raw = UnsafeRawPointer(address)
        let link = raw.loadUnaligned(as: sockaddr_dl.self)
        guard link.sdl_alen == 6, let dataOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data) else { return nil }
        // The address follows the interface name in sdl_data.
        let start = raw + dataOffset + Int(link.sdl_nlen)
        return (0..<6).map { String(format: "%02x", start.load(fromByteOffset: $0, as: UInt8.self)) }
            .joined(separator: ":")
    }

    // MARK: - Statistics

    private struct Statistics {
        var counters: NetworkInterface.Counters
        var bitsPerSecond: UInt64
    }

    /// Uses the 64-bit counters; the ones from getifaddrs wrap around at 4 billion.
    private static func readStatistics() -> [String: Statistics] {
        var request: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&request, u_int(request.count), nil, &length, nil, 0) == 0, length > 0 else { return [:] }
        // The list can grow between the two calls.
        length += 4096
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&request, u_int(request.count), &buffer, &length, nil, 0) == 0 else { return [:] }

        var statistics: [String: Statistics] = [:]
        buffer.withUnsafeBytes { bytes in
            var offset = 0
            // Every message starts with a 16-bit length, a version, and a type.
            while offset + 4 <= length {
                let messageLength = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard messageLength >= 4, offset + messageLength <= length else { break }
                defer { offset += messageLength }
                guard Int32(bytes[offset + 3]) == RTM_IFINFO2,
                      messageLength >= MemoryLayout<if_msghdr2>.size else { continue }

                let message = bytes.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                guard if_indextoname(UInt32(message.ifm_index), &nameBuffer) != nil else { continue }
                let data = message.ifm_data
                statistics[String(cString: nameBuffer)] = Statistics(
                    counters: .init(sentPackets: data.ifi_opackets,
                                    sendErrors: data.ifi_oerrors,
                                    receivedPackets: data.ifi_ipackets,
                                    receiveErrors: data.ifi_ierrors,
                                    collisions: data.ifi_collisions),
                    bitsPerSecond: data.ifi_baudrate)
            }
        }
        return statistics
    }

    // MARK: - Names and link state

    private static func readDisplayNames() -> [String: String] {
        let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? []
        var names: [String: String] = [:]
        for interface in all {
            guard let bsdName = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let name = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String? else { continue }
            names[bsdName] = name
        }
        return names
    }

    /// Nil for interfaces that don't report a link, such as the loopback interface.
    private static func linkIsActive(_ name: String, in store: SCDynamicStore?) -> Bool? {
        guard let store,
              let value = SCDynamicStoreCopyValue(store, "State:/Network/Interface/\(name)/Link" as CFString),
              let link = value as? [String: Any] else { return nil }
        return link["Active"] as? Bool
    }

    // MARK: - Hardware

    private static func readHardware(_ name: String) -> (vendor: String?, model: String?) {
        guard let matching = IOBSDNameMatching(kIOMainPortDefault, 0, name) else { return (nil, nil) }
        // This call releases the matching dictionary.
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return (nil, nil) }
        defer { IOObjectRelease(service) }

        // The details are on the controller or on the USB or PCI device above it.
        func property(_ key: String) -> Any? {
            IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                            IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
        }
        func text(_ key: String) -> String? {
            guard let value = (property(key) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !value.isEmpty else { return nil }
            return value
        }
        func pciNumber(_ key: String) -> Int? {
            guard let data = property(key) as? Data, data.count >= 2 else { return nil }
            return Int(data[data.startIndex]) | Int(data[data.startIndex + 1]) << 8
        }

        let vendor = text("IOVendor") ?? text("USB Vendor Name")
            ?? pciNumber("vendor-id").map { pciVendors[$0] ?? String(format: "0x%04x", $0) }
        var model = text("IOModel")
        if let base = model, let revision = text("IORevision"), !base.hasSuffix(revision) {
            model = "\(base)-\(revision)"
        }
        return (vendor, model ?? text("USB Product Name")
            ?? pciNumber("device-id").map { String(format: "0x%04x", $0) })
    }

    /// Makers of network hardware found in Macs and Thunderbolt adapters.
    private static let pciVendors = [
        0x106b: "Apple",
        0x10ec: "Realtek",
        0x11ab: "Marvell",
        0x14e4: "Broadcom",
        0x15b3: "Mellanox",
        0x168c: "Qualcomm Atheros",
        0x1b21: "ASMedia",
        0x1d6a: "Marvell (Aquantia)",
        0x8086: "Intel",
    ]
}
