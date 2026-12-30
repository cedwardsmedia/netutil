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

    @ObservationIgnored private var process: ToolProcess?
    @ObservationIgnored private var stopRequested = false

    var isRunning: Bool { status == .running }

    /// Starts a command, replacing any that is still running.
    func start(_ makeCommand: () throws -> ToolCommand) {
        process?.terminate()
        process = nil
        stopRequested = false
        log.clear()
        commandText = ""
        do {
            let command = try makeCommand()
            commandText = command.displayText
            let process = try ToolProcess(command)
            self.process = process
            status = .running
            Task { await follow(process) }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func stop() {
        stopRequested = true
        process?.stop()
    }

    func terminate() {
        process?.terminate()
    }

    func clear() {
        log.clear()
        if !isRunning {
            status = .idle
            commandText = ""
        }
    }

    private func follow(_ process: ToolProcess) async {
        for await event in process.events {
            // Ignore a command that has since been replaced.
            guard process === self.process else { return }
            switch event {
            case .output(let text):
                log.append(text)
            case .finished(let outcome):
                self.process = nil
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
}
