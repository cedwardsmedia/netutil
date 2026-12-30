import Foundation
import Observation

enum AppTab: Hashable, Identifiable {
    case info
    case tool(Tool)

    static let all: [AppTab] = [.info] + Tool.allCases.map(AppTab.tool)

    var id: Self { self }

    var title: String {
        switch self {
        case .info: "Info"
        case .tool(let tool): tool.title
        }
    }
}

/// Everything that should survive switching tabs.
@MainActor
@Observable
final class AppModel {
    var tab = AppTab.info

    private(set) var interfaces: [NetworkInterface] = []
    var selectedInterfaceID: String?

    var netstat = NetstatForm()
    var ping = PingForm()
    var lookup = LookupForm()
    var traceroute = TracerouteForm()
    var whois = WhoisForm()
    var finger = FingerForm()
    var portScan = PortScanForm()

    @ObservationIgnored private let sessions = Dictionary(uniqueKeysWithValues: Tool.allCases.map { ($0, ToolSession()) })
    @ObservationIgnored private let locator = ToolLocator(
        bundledDirectory: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers"),
        nmapDataDirectory: Bundle.main.resourceURL?.appendingPathComponent("nmap"))

    var selectedInterface: NetworkInterface? {
        interfaces.first { $0.id == selectedInterfaceID }
    }

    func session(for tool: Tool) -> ToolSession {
        sessions[tool]!
    }

    /// The session on the current tab, if it's a tool that is running.
    var runningSession: ToolSession? {
        guard case .tool(let tool) = tab, session(for: tool).isRunning else { return nil }
        return session(for: tool)
    }

    func run(_ tool: Tool) {
        let form: any ToolForm = switch tool {
        case .netstat: netstat
        case .ping: ping
        case .lookup: lookup
        case .traceroute: traceroute
        case .whois: whois
        case .finger: finger
        case .portScan: portScan
        }
        let locator = locator
        session(for: tool).start { try form.command(using: locator) }
    }

    /// Rereads the interfaces, or runs the current tool again.
    func refresh() {
        switch tab {
        case .info: Task { await refreshInterfaces() }
        case .tool(let tool): run(tool)
        }
    }

    func refreshInterfaces() async {
        let latest = await Task.detached { InterfaceScanner.scan() }.value
        if latest != interfaces { interfaces = latest }
        if selectedInterface == nil {
            selectedInterfaceID = NetworkInterface.preferred(in: latest)?.id
        }
    }

    func terminateAll() {
        sessions.values.forEach { $0.terminate() }
    }
}
