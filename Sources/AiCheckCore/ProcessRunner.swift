import Foundation
import Synchronization

struct ProcessOutput: Sendable {
    let status: Int32
    let stdout: Data
    let stderr: Data
}

/// Runs a program to completion. Cancelling the task or reaching the timeout terminates it.
func runProcess(
    _ executable: URL, _ arguments: [String], input: Data = Data(), folder: URL? = nil,
    environment: [String: String]? = nil, timeout: Duration
) async throws -> ProcessOutput {
    let running = RunningProcess()
    return try await withThrowingTaskGroup(of: ProcessOutput.self) { group in
        group.addTask {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    // Waiting for a process blocks its thread, which the concurrency pool must not do.
                    DispatchQueue.global(qos: .userInitiated).async {
                        continuation.resume(with: Result {
                            try running.run(executable, arguments, input, folder, environment)
                        })
                    }
                }
            } onCancel: {
                running.cancel()
            }
        }
        group.addTask {
            try await Task.sleep(for: timeout)
            throw CorrectionError.timedOut
        }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}

private final class RunningProcess: Sendable {
    private struct State {
        /// Set only while the process runs: `terminate()` on one that never launched raises an exception.
        var pid: pid_t?
        var isCancelled = false
    }

    private let state = Mutex(State())

    func cancel() {
        state.withLock {
            $0.isCancelled = true
            if let pid = $0.pid { kill(pid, SIGTERM) }
        }
    }

    func run(
        _ executable: URL, _ arguments: [String], _ input: Data, _ folder: URL?, _ environment: [String: String]?
    ) throws -> ProcessOutput {
        let process = Process()
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = folder
        if let environment { process.environment = environment }
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        try state.withLock {
            if $0.isCancelled { throw CancellationError() }
            try process.run()
            $0.pid = process.processIdentifier
        }

        // All three pipes are served at once, otherwise a full one would block the process forever.
        let stdinHandle = stdin.fileHandleForWriting, stderrHandle = stderr.fileHandleForReading
        // A process that exits early must give a write error, not a SIGPIPE that kills the app.
        _ = fcntl(stdinHandle.fileDescriptor, F_SETNOSIGPIPE, 1)
        let errors = Mutex(Data())
        let others = DispatchGroup()
        DispatchQueue.global().async(group: others) {
            try? stdinHandle.write(contentsOf: input)
            try? stdinHandle.close()
        }
        DispatchQueue.global().async(group: others) {
            let data = (try? stderrHandle.readToEnd()) ?? Data()
            errors.withLock { $0 = data }
        }
        let output = (try? stdout.fileHandleForReading.readToEnd()) ?? Data()
        others.wait()
        process.waitUntilExit()

        let isCancelled = state.withLock {
            $0.pid = nil
            return $0.isCancelled
        }
        if isCancelled { throw CancellationError() }
        return ProcessOutput(status: process.terminationStatus, stdout: output, stderr: errors.withLock { $0 })
    }
}
