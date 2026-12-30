import Foundation

/// A command-line tool the app wraps, in tab order.
enum Tool: String, CaseIterable, Identifiable, Sendable {
    case netstat, ping, lookup, traceroute, whois, finger, portScan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .netstat: "Netstat"
        case .ping: "Ping"
        case .lookup: "Lookup"
        case .traceroute: "Traceroute"
        case .whois: "Whois"
        case .finger: "Finger"
        case .portScan: "Port Scan"
        }
    }

    var summary: String {
        switch self {
        case .netstat: "Show routing tables, protocol statistics, and open sockets on this Mac."
        case .ping: "Check whether a host is reachable and how long it takes to reply."
        case .lookup: "Look up DNS records for a domain name or IP address."
        case .traceroute: "Trace the path packets take to a host."
        case .whois: "Find registration details for a domain, IP address, or network."
        case .finger: "Ask a finger server about a user, or leave out the user to ask who is logged in."
        case .portScan: "Find open TCP ports on a host. Scan only hosts you have permission to test."
        }
    }
}

/// Finds executables: the copy in macOS if there is one, otherwise the copy
/// bundled with the app.
struct ToolLocator: Sendable {
    var systemDirectories = ["/usr/bin", "/usr/sbin", "/bin", "/sbin"]
    /// Contents/Helpers in the app bundle.
    var bundledDirectory: URL?
    /// Folder holding nmap's data files.
    var nmapDataDirectory: URL?

    func locate(_ name: String) throws -> URL {
        var candidates = systemDirectories.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
        if let bundledDirectory {
            candidates.append(bundledDirectory.appendingPathComponent(name))
        }
        for url in candidates where FileManager.default.isExecutableFile(atPath: url.path) {
            return url
        }
        throw ToolError.missingTool(name)
    }
}

/// An executable with its arguments. Nothing goes through a shell, so user
/// input is never interpreted as shell syntax.
struct ToolCommand: Equatable, Sendable {
    var executable: URL
    var arguments: [String]

    /// The command as you'd type it in Terminal, for display only.
    var displayText: String {
        ([executable.lastPathComponent] + arguments).map(Self.quoted).joined(separator: " ")
    }

    private static func quoted(_ argument: String) -> String {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_./:@,+=%")
        if !argument.isEmpty, argument.unicodeScalars.allSatisfy(plain.contains) { return argument }
        return "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

enum ToolError: LocalizedError, Equatable {
    case missingTool(String)
    case emptyField(String)
    case invalidField(String)
    case invalidPorts
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingTool(let name): "Couldn't find \(name) in macOS or in this app."
        case .emptyField(let field): "Enter \(field)."
        case .invalidField(let field): "Enter \(field) without spaces or a leading hyphen."
        case .invalidPorts: "Enter ports from 1 to 65535, such as 22,80,8000-8100."
        case .launchFailed(let reason): "Couldn't start the tool: \(reason)"
        }
    }
}
