import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Runs one command and streams what it prints.
///
/// Output goes through a pseudo-terminal instead of a pipe. Most tools hold
/// back output when writing to a pipe, which would make ping and traceroute
/// appear frozen until they finish.
final class ToolProcess: @unchecked Sendable {
    enum Event: Equatable, Sendable {
        case output(String)
        case finished(Outcome)
    }

    enum Outcome: Equatable, Sendable {
        case exited(Int32)
        case signaled(Int32)
    }

    let events: AsyncStream<Event>

    private let process = Process()

    init(_ command: ToolCommand) throws {
        var primary: Int32 = -1
        var secondary: Int32 = -1
        var size = winsize(ws_row: 50, ws_col: 200, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&primary, &secondary, nil, nil, &size) == 0 else {
            throw ToolError.launchFailed(String(cString: strerror(errno)))
        }
        // Other tools started later must not inherit these.
        _ = fcntl(primary, F_SETFD, FD_CLOEXEC)
        _ = fcntl(secondary, F_SETFD, FD_CLOEXEC)

        let terminal = FileHandle(fileDescriptor: secondary, closeOnDealloc: false)
        process.executableURL = command.executable
        process.arguments = command.arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = terminal
        process.standardError = terminal
        process.environment = Self.environment
        process.currentDirectoryURL = URL(fileURLWithPath: "/")

        let (stream, continuation) = AsyncStream.makeStream(of: Event.self)
        events = stream

        // Holding our copy of the terminal open until the tool exits means the
        // reader sees all of its output before reaching the end.
        let terminalToClose = secondary
        process.terminationHandler = { _ in close(terminalToClose) }

        do {
            try process.run()
        } catch {
            close(primary)
            close(secondary)
            throw ToolError.launchFailed(error.localizedDescription)
        }

        let process = process
        let descriptor = primary
        let reader = Thread {
            Self.readAll(from: descriptor) { continuation.yield(.output($0)) }
            close(descriptor)
            process.waitUntilExit()
            let status = process.terminationStatus
            continuation.yield(.finished(process.terminationReason == .exit ? .exited(status) : .signaled(status)))
            continuation.finish()
        }
        reader.name = "Output from \(command.executable.lastPathComponent)"
        reader.start()
    }

    /// Stops the tool the way Control-C does, so ping still prints its summary.
    /// A tool that ignores that is killed after two seconds.
    func stop() {
        guard process.isRunning else { return }
        process.interrupt()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [process] in
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    /// Ends the tool immediately. Use when the app is quitting.
    func terminate() {
        if process.isRunning { process.terminate() }
    }

    private static var environment: [String: String] {
        var environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANG": "en_US.UTF-8", "TERM": "dumb"]
        environment["HOME"] = ProcessInfo.processInfo.environment["HOME"]
        return environment
    }

    private static func readAll(from descriptor: Int32, onText: (String) -> Void) {
        var decoder = StreamDecoder()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(descriptor, &buffer, buffer.count)
            if count > 0 {
                let text = decoder.decode(buffer[..<count])
                if !text.isEmpty { onText(text) }
            } else if count < 0 && errno == EINTR {
                continue
            } else {
                // The end shows up as 0 on macOS and as EIO on Linux.
                break
            }
        }
        let rest = decoder.finish()
        if !rest.isEmpty { onText(rest) }
    }
}
