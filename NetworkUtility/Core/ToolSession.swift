import Foundation
import Observation

/// The output and running state of one tool's tab.
@MainActor
@Observable
final class ToolSession {
    enum Status: Equatable {
        case idle
        case running
        case finished
        case stopped
        case failed(String)
    }

    private(set) var log = OutputLog()
    private(set) var status = Status.idle
    private(set) var commandText = ""
    /// How much of a port scan is done, from 0 to 1. Other tools don't report it.
    private(set) var progress: Double?

    @ObservationIgnored private var processes: [ToolProcess] = []
    @ObservationIgnored private var stopRequested = false
    /// Changes with each start, so that leftovers of a replaced run are ignored.
    @ObservationIgnored private var runID = 0

    var isRunning: Bool { status == .running }

    /// Starts a command, replacing any that is still running.
    func start(_ makeCommand: () throws -> ToolCommand) {
        reset()
        do {
            let command = try makeCommand()
            commandText = command.displayText
            let process = try ToolProcess(command)
            processes = [process]
            status = .running
            Task { [runID] in await follow(process, runID: runID) }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Starts a port scan, replacing any that is still running.
    func startScan(_ makeScan: () throws -> PortScan) {
        reset()
        do {
            let scan = try makeScan()
            commandText = scan.displayText
            status = .running
            progress = 0
            Task { [runID] in await run(scan, runID: runID) }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func stop() {
        stopRequested = true
        processes.forEach { $0.stop() }
    }

    func terminate() {
        stopRequested = true
        processes.forEach { $0.terminate() }
    }

    func clear() {
        log.clear()
        if !isRunning {
            status = .idle
            commandText = ""
        }
    }

    private func reset() {
        processes.forEach { $0.terminate() }
        processes = []
        runID += 1
        stopRequested = false
        progress = nil
        commandText = ""
        log.clear()
    }

    private func follow(_ process: ToolProcess, runID: Int) async {
        for await event in process.events {
            guard runID == self.runID else { return }
            switch event {
            case .output(let text):
                log.append(text)
            case .finished(let outcome):
                processes = []
                status = finalStatus(for: outcome)
            }
        }
    }

    private func finalStatus(for outcome: ToolProcess.Outcome) -> Status {
        if stopRequested { return .stopped }
        switch outcome {
        case .exited(0): return .finished
        case .exited(let code): return .failed("Ended with exit code \(code)")
        case .signaled(let signal): return .failed("Ended by signal \(signal)")
        }
    }

    // MARK: - Port scan

    /// The parts of a scan that its workers share.
    @MainActor
    private final class ScanState {
        var next = 0
        var finished = 0
        var openPorts = 0
        var failure: String?
    }

    private func run(_ scan: PortScan, runID: Int) async {
        let state = ScanState()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<min(PortScan.maximumRunning, scan.commands.count) {
                group.addTask { await self.work(on: scan, state: state, runID: runID) }
            }
        }
        guard runID == self.runID else { return }
        processes = []
        progress = nil
        if stopRequested {
            status = .stopped
        } else if let failure = state.failure {
            status = .failed(failure)
        } else {
            if state.openPorts == 0 { log.append("No open ports found.\n") }
            status = .finished
        }
    }

    /// Runs one part of the scan after another until none are left.
    private func work(on scan: PortScan, state: ScanState, runID: Int) async {
        while runID == self.runID, !stopRequested, state.failure == nil, state.next < scan.commands.count {
            let command = scan.commands[state.next]
            state.next += 1
            let process: ToolProcess
            do {
                process = try ToolProcess(command)
            } catch {
                state.failure = error.localizedDescription
                return
            }
            processes.append(process)

            // Pass on whole lines, so that output from two processes can't mix.
            var partialLine = ""
            for await event in process.events {
                guard runID == self.runID else { return }
                switch event {
                case .output(let text):
                    var lines = (partialLine + text).components(separatedBy: "\n")
                    partialLine = lines.removeLast()
                    lines.forEach { report($0, state: state) }
                case .finished(let outcome):
                    if !partialLine.isEmpty { report(partialLine, state: state) }
                    // nc exits with 1 when none of its ports are open.
                    if case .signaled(let signal) = outcome, !stopRequested, state.failure == nil {
                        state.failure = "Ended by signal \(signal)"
                    }
                }
            }
            processes.removeAll { $0 === process }
            state.finished += 1
            progress = Double(state.finished) / Double(scan.commands.count)
        }
    }

    /// nc prints nothing about closed ports, so a line is either an open port or
    /// a problem, such as an unknown host, that would repeat for every part.
    private func report(_ line: String, state: ScanState) {
        guard state.failure == nil else { return }
        log.append(line + "\n")
        if line.hasSuffix("succeeded!") {
            state.openPorts += 1
        } else {
            state.failure = "Couldn't finish the scan"
            processes.forEach { $0.stop() }
        }
    }
}
