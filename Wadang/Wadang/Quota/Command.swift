import Foundation

/// Runs a command-line tool and collects what it prints, off the main thread, with a time limit.
/// Its error output is discarded and nothing it prints is logged.
nonisolated enum Command {
    enum Failure: Error, Equatable {
        case timedOut
        /// The tool exited with this status (a status of 0 is a success unless `until` never matched).
        case exited(Int32)
    }

    /// Runs `executable` and returns its standard output.
    /// - `input` is written to its standard input. When `until` is given, standard input stays open
    ///   and the tool is stopped as soon as `until` accepts the output so far: for servers that
    ///   answer and keep running. Without `until`, standard input is closed after `input` and the
    ///   tool must exit with status 0.
    /// - `directory` is where it runs; by default wherever this app does.
    static func run(_ executable: URL, _ arguments: [String], environment: [String: String],
                    directory: URL? = nil, input: Data? = nil, timeout: TimeInterval,
                    until: (@Sendable (Data) -> Bool)? = nil) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            Run(executable: executable, arguments: arguments, environment: environment, directory: directory,
                input: input, timeout: timeout, until: until, continuation: continuation).start()
        }
    }

    /// The environment a tool sees: this app's, with the tool's own folder and the usual install
    /// folders first on the PATH (an app started from the Dock does not get the shell's PATH).
    static func environment(for executable: URL, home: String, adding extra: [String: String] = [:]) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let dirs = [executable.deletingLastPathComponent().path] + ToolLocator.usualDirectories(home: home)
            + (env["PATH"] ?? "").split(separator: ":").map(String.init)
        var seen = Set<String>()
        env["PATH"] = dirs.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: ":")
        env.merge(extra) { _, new in new }
        return env
    }

    /// One run: whichever of the result, the tool's exit and the time limit comes first settles it.
    /// Settling closes both pipes and lets go of the process, so nothing outlives the run.
    private final class Run: @unchecked Sendable {
        private let process = Process()
        private let output = Pipe()
        private let inputPipe: Pipe?
        private let input: Data?
        private let timeout: TimeInterval
        private let until: (@Sendable (Data) -> Bool)?
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Data, Error>?
        private var data = Data()
        private var reachedEnd = false
        private var exited = false

        init(executable: URL, arguments: [String], environment: [String: String], directory: URL?,
             input: Data?, timeout: TimeInterval, until: (@Sendable (Data) -> Bool)?,
             continuation: CheckedContinuation<Data, Error>) {
            process.executableURL = executable
            process.arguments = arguments
            process.environment = environment
            if let directory { process.currentDirectoryURL = directory }
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            inputPipe = input == nil ? nil : Pipe()
            process.standardInput = inputPipe ?? FileHandle.nullDevice
            self.input = input
            self.timeout = timeout
            self.until = until
            self.continuation = continuation
        }

        func start() {
            output.fileHandleForReading.readabilityHandler = { [self] handle in
                let chunk = handle.availableData
                lock.lock()
                if chunk.isEmpty { reachedEnd = true } else { data.append(chunk) }
                let soFar = data, end = reachedEnd, gone = exited
                lock.unlock()
                if let until, until(soFar) {
                    settle(.success(soFar))
                } else if end {
                    handle.readabilityHandler = nil
                    if gone { settleAfterExit() }
                }
            }
            process.terminationHandler = { [self] _ in
                lock.lock()
                exited = true
                let end = reachedEnd
                lock.unlock()
                // The output normally ends with the tool; if something it started still holds the
                // pipe open, give the last bytes a moment and settle anyway.
                if end {
                    settleAfterExit()
                } else {
                    DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { [self] in settleAfterExit() }
                }
            }
            do {
                try process.run()
            } catch {
                settle(.failure(error))
                return
            }
            if let input, let inputPipe {
                let writer = inputPipe.fileHandleForWriting
                try? writer.write(contentsOf: input)
                if until == nil { try? writer.close() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [self] in settle(.failure(Failure.timedOut)) }
        }

        private func settleAfterExit() {
            lock.lock()
            let soFar = data
            lock.unlock()
            if until != nil {
                // A server that stopped before answering.
                settle(.failure(Failure.exited(process.terminationStatus)))
            } else if process.terminationStatus == 0 {
                settle(.success(soFar))
            } else {
                settle(.failure(Failure.exited(process.terminationStatus)))
            }
        }

        private func settle(_ result: Result<Data, Error>) {
            lock.lock()
            let waiting = continuation
            continuation = nil
            lock.unlock()
            guard let waiting else { return }
            output.fileHandleForReading.readabilityHandler = nil
            if process.isRunning { process.terminate() }
            // The process holds this run through its handler: let go, and close what is still open.
            process.terminationHandler = nil
            try? output.fileHandleForReading.close()
            try? output.fileHandleForWriting.close()
            try? inputPipe?.fileHandleForWriting.close()
            try? inputPipe?.fileHandleForReading.close()
            waiting.resume(with: result)
        }
    }
}

/// Finds a command-line tool the way a login shell would, without starting one.
nonisolated enum ToolLocator {
    /// Where the official installers and package managers put tools; an app's PATH lacks most of them.
    static func usualDirectories(home: String) -> [String] {
        ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin", "\(home)/bin"]
    }

    /// The first executable called `name` in the usual folders, then on `path`.
    static func locate(_ name: String, home: String, path: String?,
                       isExecutable: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> URL? {
        let dirs = usualDirectories(home: home) + (path ?? "").split(separator: ":").map(String.init)
        for dir in dirs where !dir.isEmpty {
            let candidate = (dir as NSString).appendingPathComponent(name)
            if isExecutable(candidate) { return URL(fileURLWithPath: candidate) }
        }
        return nil
    }
}
