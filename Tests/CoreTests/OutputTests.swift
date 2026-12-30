import XCTest
@testable import Core

final class OutputTests: XCTestCase {
    private func shell(_ script: String) -> ToolCommand {
        ToolCommand(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", script])
    }

    private func collect(_ command: ToolCommand) async throws -> (String, ToolProcess.Outcome?) {
        var text = ""
        var outcome: ToolProcess.Outcome?
        for await event in try ToolProcess(command).events {
            switch event {
            case .output(let piece): text += piece
            case .finished(let result): outcome = result
            }
        }
        return (text, outcome)
    }

    func testDecoderHandlesSplitCharacters() {
        var decoder = StreamDecoder()
        let bytes = Array("aé→😀z\r\n".utf8)
        XCTAssertEqual(bytes.map { decoder.decode([$0]) }.joined() + decoder.finish(), "aé→😀z\n")
        XCTAssertEqual(decoder.decode([0x61, 0xE9, 0x62]), "a\u{FFFD}b")
        XCTAssertEqual(decoder.decode([0xF0, 0x9F]), "")
        XCTAssertEqual(decoder.finish(), "\u{FFFD}")
    }

    func testLogDropsOldestOutput() {
        var log = OutputLog(limit: 100)
        for number in 0..<30 { log.append(String(format: "line %02d\n", number)) }
        XCTAssertLessThanOrEqual(log.text.utf8.count, 100)
        XCTAssertTrue(log.text.hasSuffix("line 29\n"))
        XCTAssertGreaterThan(log.generation, 0)
        log.clear()
        XCTAssertTrue(log.isEmpty)
    }

    func testOutputAndExitCode() async throws {
        let (text, outcome) = try await collect(shell("echo out; echo err >&2; exit 3"))
        XCTAssertEqual(text, "out\nerr\n")
        XCTAssertEqual(outcome, .exited(3))
    }

    func testToolSeesATerminal() async throws {
        let (text, _) = try await collect(shell("test -t 1 && echo terminal"))
        XCTAssertEqual(text, "terminal\n")
    }

    func testNoOutputIsLostWhenTheToolExits() async throws {
        let (text, _) = try await collect(shell("i=0; while [ $i -lt 20000 ]; do echo \"line $i\"; i=$((i+1)); done"))
        let lines = text.split(separator: "\n")
        XCTAssertEqual(lines.count, 20_000)
        XCTAssertEqual(lines.last, "line 19999")
    }

    func testOutputArrivesWhileTheToolRuns() async throws {
        let process = try ToolProcess(shell("echo first; exec sleep 30"))
        let start = Date()
        for await event in process.events {
            if event == .output("first\n") { break }
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        process.terminate()
    }

    func testStopInterruptsLikeControlC() async throws {
        let process = try ToolProcess(shell("trap 'echo summary; exit 0' INT; echo ready; while :; do sleep 0.1; done"))
        var text = ""
        var outcome: ToolProcess.Outcome?
        for await event in process.events {
            switch event {
            case .output(let piece):
                text += piece
                if piece.contains("ready") { process.stop() }
            case .finished(let result): outcome = result
            }
        }
        XCTAssertTrue(text.contains("summary"))
        XCTAssertEqual(outcome, .exited(0))
    }

    func testStopKillsAToolThatIgnoresInterrupts() async throws {
        let process = try ToolProcess(shell("trap '' INT; echo ready; while :; do sleep 0.1; done"))
        var outcome: ToolProcess.Outcome?
        for await event in process.events {
            if case .output = event { process.stop() }
            if case .finished(let result) = event { outcome = result }
        }
        XCTAssertEqual(outcome, .signaled(9))
    }

    func testMissingExecutableIsReported() {
        let command = ToolCommand(executable: URL(fileURLWithPath: "/nonexistent/tool"), arguments: [])
        XCTAssertThrowsError(try ToolProcess(command))
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(condition())
    }

    @MainActor
    func testSessionReplacesARunningCommand() async throws {
        let session = ToolSession()
        session.start { shell("echo old; exec sleep 30") }
        try await waitUntil { session.log.text == "old\n" }
        session.start { shell("echo new") }
        try await waitUntil { session.status == .finished }
        XCTAssertEqual(session.log.text, "new\n")

        session.start { shell("exit 2") }
        try await waitUntil { !session.isRunning }
        XCTAssertEqual(session.status, .failed("Ended with exit code 2"))

        session.start { throw ToolError.invalidPorts }
        XCTAssertEqual(session.status, .failed(ToolError.invalidPorts.localizedDescription))

        session.start { shell("echo x; exec sleep 30") }
        try await waitUntil { !session.log.isEmpty }
        session.stop()
        try await waitUntil { !session.isRunning }
        XCTAssertEqual(session.status, .stopped)
    }
}
