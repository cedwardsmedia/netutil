import XCTest
@testable import Core

final class CommandTests: XCTestCase {
    private var root: URL!
    private var locator: ToolLocator!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try install(["netstat", "dig", "traceroute", "traceroute6", "whois", "finger", "nc"], in: "usr")
        try install(["ping", "ping6"], in: "sbin")
        locator = ToolLocator(directories: ["usr", "sbin"].map { root.appendingPathComponent($0).path })
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func install(_ names: [String], in folder: String) throws {
        let directory = root.appendingPathComponent(folder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in names {
            let path = directory.appendingPathComponent(name).path
            XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data(), attributes: [.posixPermissions: 0o755]))
        }
    }

    private func arguments(_ form: some ToolForm) throws -> [String] {
        try form.command(using: locator).arguments
    }

    private func assertRejected(_ form: some ToolForm, _ expected: ToolError? = nil, line: UInt = #line) {
        XCTAssertThrowsError(try form.command(using: locator), line: line) { error in
            if let expected { XCTAssertEqual(error as? ToolError, expected, line: line) }
        }
    }

    func testToolsAreFoundInEveryDirectory() throws {
        XCTAssertTrue(try locator.locate("finger").path.hasSuffix("/usr/finger"))
        XCTAssertTrue(try locator.locate("ping").path.hasSuffix("/sbin/ping"))
        XCTAssertThrowsError(try locator.locate("nonesuch")) {
            XCTAssertEqual($0 as? ToolError, .missingTool("nonesuch"))
        }
    }

    func testNetstat() throws {
        XCTAssertEqual(try arguments(NetstatForm()), ["-r", "-n"])
        XCTAssertEqual(try arguments(NetstatForm(report: .sockets)), ["-a", "-n"])
    }

    func testPing() throws {
        XCTAssertEqual(try arguments(PingForm(host: " example.com ", count: 4)), ["-c", "4", "example.com"])
        XCTAssertEqual(try arguments(PingForm(host: "example.com", isLimited: false)), ["example.com"])
        let v6 = try PingForm(host: "2001:db8::1").command(using: locator)
        XCTAssertEqual(v6.executable.lastPathComponent, "ping6")
    }

    func testLookup() throws {
        XCTAssertEqual(try arguments(LookupForm(name: "example.com", recordType: "MX")), ["-t", "MX", "-q", "example.com"])
        XCTAssertEqual(try arguments(LookupForm(name: "example.com", server: "9.9.9.9")),
                       ["@9.9.9.9", "-t", "A", "-q", "example.com"])
        XCTAssertEqual(try arguments(LookupForm(name: "192.0.2.1")), ["-x", "192.0.2.1"])
        XCTAssertEqual(try arguments(LookupForm(name: "2001:db8::1")), ["-x", "2001:db8::1"])
    }

    func testTraceroute() throws {
        XCTAssertEqual(try arguments(TracerouteForm(host: "example.com", resolvesNames: false)), ["-n", "example.com"])
        XCTAssertEqual(try TracerouteForm(host: "::1").command(using: locator).executable.lastPathComponent, "traceroute6")
    }

    func testWhois() throws {
        XCTAssertEqual(try arguments(WhoisForm(query: "example.com")), ["example.com"])
        XCTAssertEqual(try arguments(WhoisForm(query: "n 192.0.2.1", server: "whois.arin.net")),
                       ["-h", "whois.arin.net", "n 192.0.2.1"])
    }

    func testFinger() throws {
        XCTAssertEqual(try arguments(FingerForm(user: "ann", host: "example.com")), ["ann@example.com"])
        XCTAssertEqual(try arguments(FingerForm(host: "example.com")), ["@example.com"])
        assertRejected(FingerForm(user: "ann"))
    }

    private func assertScanRejected(_ form: PortScanForm, _ expected: ToolError? = nil, line: UInt = #line) {
        XCTAssertThrowsError(try form.scan(using: locator), line: line) { error in
            if let expected { XCTAssertEqual(error as? ToolError, expected, line: line) }
        }
    }

    func testPortScan() throws {
        let scan = try PortScanForm(host: "example.com", ports: "80, 20-30").scan(using: locator)
        XCTAssertEqual(scan.displayText, "nc -z -G 1 example.com 20-30; nc -z -G 1 example.com 80")
        XCTAssertEqual(scan.commands.map(\.arguments), [["-z", "-G", "1", "example.com", "20-27"],
                                                        ["-z", "-G", "1", "example.com", "28-30"],
                                                        ["-z", "-G", "1", "example.com", "80"]])
        assertScanRejected(PortScanForm(host: "example.com", ports: "90-80"), .invalidPorts)
        assertScanRejected(PortScanForm(host: "192.0.2.0/24"), .singleHostOnly)
        assertScanRejected(PortScanForm(host: "-l"))
    }

    func testPortScanCoversEveryPortOnce() throws {
        for ports in ["1-1024", "1-65535", "443", "65535"] {
            let scan = try PortScanForm(host: "::1", ports: ports).scan(using: locator)
            let covered = try scan.commands.flatMap { try Field.ports($0.arguments.last!).flatMap(Array.init) }
            XCTAssertEqual(covered, try Field.ports(ports).flatMap(Array.init), ports)
            XCTAssertLessThanOrEqual(scan.commands.count, 300, ports)
        }
    }

    func testPortLists() throws {
        XCTAssertEqual(try Field.ports("22"), [22...22])
        XCTAssertEqual(try Field.ports("1-65535"), [1...65535])
        XCTAssertEqual(try Field.ports("8000-8100, 22"), [22...22, 8000...8100])
        XCTAssertEqual(try Field.ports("22,20-30,25-40,41,22"), [20...41])
        for invalid in ["", "0", "65536", "80-", "-80", "1-2-3", "http", "22,,80", "-oN/tmp/x", "٣"] {
            XCTAssertThrowsError(try Field.ports(invalid), invalid)
        }
    }

    func testInputCannotAddOptions() {
        assertRejected(PingForm(host: "-f"))
        assertRejected(PingForm(host: "example.com -f"))
        assertRejected(PingForm(host: "example.com\n-f"))
        assertRejected(PingForm(host: "   "), .emptyField("a host name or IP address"))
        assertRejected(LookupForm(name: "example.com", server: "-f/etc/passwd"))
        assertRejected(WhoisForm(query: "-h evil.example"))
        assertRejected(FingerForm(user: "-l", host: "example.com"))
    }

    func testDisplayTextIsQuotedForTheShell() {
        let command = ToolCommand(executable: URL(fileURLWithPath: "/usr/bin/whois"), arguments: ["-h", "a.b", "it's $HOME"])
        XCTAssertEqual(command.displayText, #"whois -h a.b 'it'\''s $HOME'"#)
    }

    func testInterfaceFormatting() {
        var ethernet = NetworkInterface(id: "en0", displayName: "Ethernet", bitsPerSecond: 1_000_000_000)
        XCTAssertEqual(ethernet.menuTitle, "Ethernet (en0)")
        XCTAssertEqual(ethernet.linkSpeedText, "0 Mbit/s")
        ethernet.isActive = true
        XCTAssertEqual(ethernet.linkSpeedText, "1 Gbit/s")
        ethernet.bitsPerSecond = 2_500_000_000
        XCTAssertEqual(ethernet.linkSpeedText, "2.5 Gbit/s")
        ethernet.bitsPerSecond = 100_000_000
        XCTAssertEqual(ethernet.linkSpeedText, "100 Mbit/s")
        ethernet.bitsPerSecond = 0
        XCTAssertEqual(ethernet.linkSpeedText, "—")

        let list = [NetworkInterface(id: "utun10"), NetworkInterface(id: "lo0"), NetworkInterface(id: "utun2"),
                    NetworkInterface(id: "en1", displayName: "Wi-Fi", addresses: ["192.0.2.5"], isActive: true),
                    NetworkInterface(id: "en0", displayName: "Ethernet")]
            .sorted(by: NetworkInterface.menuOrder)
        XCTAssertEqual(list.map(\.id), ["en0", "en1", "lo0", "utun2", "utun10"])
        XCTAssertEqual(NetworkInterface.preferred(in: list)?.id, "en1")
    }
}
