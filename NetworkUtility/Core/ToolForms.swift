import Foundation

/// The options on a tool's tab, and how they become a command.
protocol ToolForm {
    func command(using locator: ToolLocator) throws -> ToolCommand
}

struct NetstatForm: ToolForm, Equatable {
    enum Report: String, CaseIterable, Identifiable {
        case routes, statistics, multicast, sockets

        var id: String { rawValue }

        var title: String {
            switch self {
            case .routes: "Routing table"
            case .statistics: "Statistics for each protocol"
            case .multicast: "Multicast information"
            case .sockets: "All current sockets"
            }
        }

        var arguments: [String] {
            switch self {
            case .routes: ["-r", "-n"]
            case .statistics: ["-s"]
            case .multicast: ["-g", "-n"]
            case .sockets: ["-a", "-n"]
            }
        }
    }

    var report = Report.routes

    func command(using locator: ToolLocator) throws -> ToolCommand {
        ToolCommand(executable: try locator.locate("netstat"), arguments: report.arguments)
    }
}

struct PingForm: ToolForm, Equatable {
    var host = ""
    var isLimited = true
    var count = 10

    func command(using locator: ToolLocator) throws -> ToolCommand {
        let host = try Field.host(host)
        // macOS has a separate tool for IPv6 addresses.
        let tool = try locator.locate(Field.isIPv6(host) ? "ping6" : "ping")
        let limit = isLimited ? ["-c", String(max(1, count))] : []
        return ToolCommand(executable: tool, arguments: limit + [host])
    }
}

struct LookupForm: ToolForm, Equatable {
    static let recordTypes = ["A", "AAAA", "ANY", "CAA", "CNAME", "HTTPS", "MX", "NS", "PTR", "SOA", "SRV", "TXT"]

    var name = ""
    var recordType = "A"
    var server = ""

    func command(using locator: ToolLocator) throws -> ToolCommand {
        let name = try Field.token(name, label: "a domain name or IP address")
        var arguments: [String] = []
        if let server = try Field.optionalToken(server, label: "the DNS server") {
            arguments.append("@" + server)
        }
        if Field.isIPv4(name) || Field.isIPv6(name) {
            arguments += ["-x", name]
        } else {
            // -q keeps dig from reading the name as an option or a server.
            arguments += ["-t", recordType, "-q", name]
        }
        return ToolCommand(executable: try locator.locate("dig"), arguments: arguments)
    }
}

struct TracerouteForm: ToolForm, Equatable {
    var host = ""
    var resolvesNames = true

    func command(using locator: ToolLocator) throws -> ToolCommand {
        let host = try Field.host(host)
        let tool = try locator.locate(Field.isIPv6(host) ? "traceroute6" : "traceroute")
        return ToolCommand(executable: tool, arguments: (resolvesNames ? [] : ["-n"]) + [host])
    }
}

struct WhoisForm: ToolForm, Equatable {
    var query = ""
    var server = ""

    func command(using locator: ToolLocator) throws -> ToolCommand {
        // Some registries accept queries with spaces, such as "n 192.0.2.1".
        let query = try Field.token(query, label: "a domain, IP address, or network", allowsSpaces: true)
        let server = try Field.optionalToken(server, label: "the whois server")
        return ToolCommand(executable: try locator.locate("whois"),
                           arguments: (server.map { ["-h", $0] } ?? []) + [query])
    }
}

struct FingerForm: ToolForm, Equatable {
    var user = ""
    var host = ""

    func command(using locator: ToolLocator) throws -> ToolCommand {
        let user = try Field.optionalToken(user, label: "the user name") ?? ""
        let host = try Field.host(host)
        return ToolCommand(executable: try locator.locate("finger"), arguments: ["\(user)@\(host)"])
    }
}

/// Port Scan runs `nc`, which checks one port at a time and prints a line for
/// each open one. A host that ignores connections uses up the whole timeout on
/// every port, so the ports are shared out among many copies of `nc`.
struct PortScanForm: Equatable {
    var host = ""
    var ports = "1-1024"

    func scan(using locator: ToolLocator) throws -> PortScan {
        let host = try Field.host(host)
        guard !host.contains("/") else { throw ToolError.singleHostOnly }
        return PortScan(executable: try locator.locate("nc"), host: host, ports: try Field.ports(ports))
    }
}

struct PortScan: Equatable, Sendable {
    /// Each copy of `nc` holds a few open files, and an app may have only 256.
    static let maximumRunning = 32

    let commands: [ToolCommand]
    /// The same scan without the splitting, for display only.
    let displayText: String

    init(executable: URL, host: String, ports: [ClosedRange<Int>]) {
        func command(_ range: ClosedRange<Int>) -> ToolCommand {
            let text = range.count == 1 ? "\(range.lowerBound)" : "\(range.lowerBound)-\(range.upperBound)"
            // -z closes each connection at once; -G is the timeout in seconds.
            return ToolCommand(executable: executable, arguments: ["-z", "-G", "1", host, text])
        }
        // Small pieces show results sooner, but a big scan mustn't start
        // thousands of processes.
        let size = max(8, ports.reduce(0) { $0 + $1.count } / 256)
        commands = ports.flatMap { range in
            stride(from: range.lowerBound, through: range.upperBound, by: size).map { start in
                command(start...min(start + size - 1, range.upperBound))
            }
        }
        displayText = ports.map { command($0).displayText }.joined(separator: "; ")
    }
}

/// Checks user input before it becomes a command-line argument.
enum Field {
    static func host(_ text: String) throws -> String {
        try token(text, label: "a host name or IP address")
    }

    static func optionalToken(_ text: String, label: String) throws -> String? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : try token(text, label: label)
    }

    static func token(_ text: String, label: String, allowsSpaces: Bool = false) throws -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw ToolError.emptyField(label) }
        var forbidden = CharacterSet.controlCharacters.union(.newlines)
        if !allowsSpaces { forbidden.formUnion(.whitespaces) }
        // A leading hyphen would be read as an option by the tool.
        guard !value.hasPrefix("-"), value.rangeOfCharacter(from: forbidden) == nil else {
            throw ToolError.invalidField(label)
        }
        return value
    }

    /// Reads comma-separated ports and ranges, such as "22,80,8000-8100", into
    /// ascending ranges with overlaps merged.
    static func ports(_ text: String) throws -> [ClosedRange<Int>] {
        let value = text.filter { !$0.isWhitespace }
        let ranges = try value.split(separator: ",", omittingEmptySubsequences: false).map { part in
            let bounds = part.split(separator: "-", omittingEmptySubsequences: false).map { bound -> Int in
                bound.allSatisfy { $0.isASCII && $0.isNumber } ? Int(bound) ?? 0 : 0
            }
            guard (1...2).contains(bounds.count),
                  bounds.allSatisfy({ (1...65535).contains($0) }),
                  bounds[0] <= bounds[bounds.count - 1]
            else { throw ToolError.invalidPorts }
            return bounds[0]...bounds[bounds.count - 1]
        }
        var merged: [ClosedRange<Int>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, range.lowerBound <= last.upperBound + 1 {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    static func isIPv4(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { part in
            part.allSatisfy { $0.isASCII && $0.isNumber } && Int(part).map { $0 <= 255 } == true
        }
    }

    /// Host names never contain a colon, so its presence is enough.
    static func isIPv6(_ text: String) -> Bool {
        text.contains(":")
    }
}
