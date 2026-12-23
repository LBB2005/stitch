import Foundation

/// Runs the person's own `claude` command-line tool (Claude Code) for one Ask AI request: the prompt goes in on
/// stdin, the answer streams back as `AIAnalysis.Event`s. Cancelling the task stops the tool, and so does a run
/// that prints nothing for `idleTimeout` or runs past `timeout`. It runs in an empty folder of its own, so no
/// project's files or settings are near it.
enum AIRunner {
    enum Failure: LocalizedError, Equatable {
        case couldNotStart(String)
        case timedOut
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .couldNotStart(let why): "Claude Code couldn't be started (\(why))."
            case .timedOut: "Claude Code took too long to answer, so it was stopped."
            case .failed(let message): message
            }
        }
    }

    /// Returns the whole answer. `onEvent` gets each piece as it streams in, on a background thread.
    static func run(cli: URL, arguments: [String], prompt: String, in folder: URL,
                    environment: [String: String] = ProcessInfo.processInfo.environment,
                    timeout: TimeInterval = 300, idleTimeout: TimeInterval = 120,
                    onEvent: @escaping @Sendable (AIAnalysis.Event) -> Void) async throws -> String {
        try Task.checkCancellation()
        let run = AIRun(cli: cli, arguments: arguments, folder: folder, environment: environment, onEvent: onEvent)
        live.add(run)
        defer { live.remove(run) }
        return try await withTaskCancellationHandler {
            try await run.start(prompt: prompt, timeout: timeout, idleTimeout: idleTimeout)
        } onCancel: {
            run.cancel()
        }
    }

    /// Stops every run still going: Stitch is quitting, and a tool left running would go on using the
    /// person's Claude usage for an answer nobody will see.
    static func stopAll() {
        for run in live.all { run.cancel() }
    }

    /// Runs still going.
    static var liveCount: Int { live.all.count }

    fileprivate static let live = LiveRuns()

    /// The environment the tool runs in: the app's own, with the folders Claude Code's installers use put on
    /// PATH (an app started from the Dock gets a bare one), and nothing that would tie it to another session.
    static func environment(base: [String: String], cli: URL, home: URL) -> [String: String] {
        var env = base
        // Node from a version manager, after the usual places, for installs started by `#!/usr/bin/env node`.
        let node = AIAnalysis.nodeFolders(home: home).map(\.path).filter {
            var folder: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0, isDirectory: &folder) && folder.boolValue
        }
        let extra = [cli.deletingLastPathComponent().path, home.appendingPathComponent(".local/bin").path,
                     "/opt/homebrew/bin", "/usr/local/bin"] + node + ["/usr/bin", "/bin"]
        let current = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        var path: [String] = []
        for p in extra + current where !p.isEmpty && !path.contains(p) { path.append(p) }
        env["PATH"] = path.joined(separator: ":")
        for key in env.keys where key.hasPrefix("CLAUDE_CODE_") || key == "CLAUDECODE" || key == "CLAUDE_PROJECT_DIR" {
            env.removeValue(forKey: key)
        }
        return env
    }
}

/// The runs still going, so quitting can stop them.
fileprivate final class LiveRuns: @unchecked Sendable {
    private let lock = NSLock()
    private var runs: [ObjectIdentifier: AIRun] = [:]

    func add(_ run: AIRun) { lock.withLock { runs[ObjectIdentifier(run)] = run } }
    func remove(_ run: AIRun) { lock.withLock { _ = runs.removeValue(forKey: ObjectIdentifier(run)) } }
    var all: [AIRun] { lock.withLock { Array(runs.values) } }
}

/// One run: the process, its pipes and what has come back. `Process` isn't Sendable; it is only started,
/// checked and terminated (all thread-safe), and everything else is behind the lock.
fileprivate final class AIRun: @unchecked Sendable {
    private let process = Process()
    private let output = Pipe()
    private let errors = Pipe()
    private let input = Pipe()
    private let onEvent: @Sendable (AIAnalysis.Event) -> Void
    private let lock = NSLock()
    private var parser = AIAnalysis.StreamParser()
    private var answer: String?
    private var failure: String?
    private var streamed = ""
    private var errorText = Data()
    private var cancelled = false
    private var timedOut = false
    private var lastOutput = Date()
    private var outputDone = false
    /// The end of the output is being handled (it happens once).
    private var ending = false
    private var exited = false
    private var continuation: CheckedContinuation<String, Error>?

    init(cli: URL, arguments: [String], folder: URL, environment: [String: String],
         onEvent: @escaping @Sendable (AIAnalysis.Event) -> Void) {
        process.executableURL = cli
        process.arguments = arguments
        process.currentDirectoryURL = folder
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        self.onEvent = onEvent
    }

    func start(prompt: String, timeout: TimeInterval, idleTimeout: TimeInterval) async throws -> String {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            lock.withLock { continuation = cont }
            output.fileHandleForReading.readabilityHandler = { [weak self] handle in
                self?.received(handle.availableData)
            }
            errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil; return }
                self?.keepError(data)
            }
            process.terminationHandler = { [weak self] _ in
                guard let self else { return }
                lock.withLock { exited = true }
                finishIfDone()
                // Something the tool started may hold its output open after it exits: what it wrote is in by
                // now, so don't wait for that child.
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [weak self] in self?.endOutput() }
            }
            do {
                try process.run()
            } catch {
                output.fileHandleForReading.readabilityHandler = nil
                errors.fileHandleForReading.readabilityHandler = nil
                process.terminationHandler = nil
                let pending = lock.withLock { () -> CheckedContinuation<String, Error>? in
                    defer { continuation = nil }
                    return continuation
                }
                pending?.resume(throwing: AIRunner.Failure.couldNotStart(error.localizedDescription))
                return
            }
            // Cancelled between the check above and the launch.
            if lock.withLock({ cancelled }) { process.terminate() }
            // The prompt can be long: it's written from another thread, so a tool that answers before reading it
            // all can't deadlock with us, and a write to a tool that already quit fails instead of killing Stitch.
            let writer = input.fileHandleForWriting
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            let data = Data(prompt.utf8)
            DispatchQueue.global(qos: .userInitiated).async {
                try? writer.write(contentsOf: data)
                try? writer.close()
            }
            watch(timeout: timeout, idleTimeout: idleTimeout, started: Date())
        }
    }

    func cancel() {
        lock.withLock { cancelled = true }
        if process.isRunning { process.terminate() }
    }

    private func keepError(_ data: Data) {
        lock.withLock { if errorText.count < 20_000 { errorText.append(data) } }
    }

    private func watch(timeout: TimeInterval, idleTimeout: TimeInterval, started: Date) {
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, process.isRunning else { return }
            let idle = lock.withLock { Date().timeIntervalSince(lastOutput) }
            if Date().timeIntervalSince(started) > timeout || idle > idleTimeout {
                lock.withLock { timedOut = true }
                process.terminate()
                return
            }
            watch(timeout: timeout, idleTimeout: idleTimeout, started: started)
        }
    }

    private func received(_ data: Data) {
        if data.isEmpty { return endOutput() }
        let events = lock.withLock {
            lastOutput = Date()
            return parser.feed(data)
        }
        handle(events)
    }

    /// The output is read to the end (or no more is waited for): once only.
    private func endOutput() {
        let first = lock.withLock { () -> Bool in
            guard !ending else { return false }
            ending = true
            return true
        }
        guard first else { return }
        output.fileHandleForReading.readabilityHandler = nil
        // The last line is parsed before the output counts as done, so finishing never misses the answer.
        handle(lock.withLock { parser.finish() })
        lock.withLock { outputDone = true }
        finishIfDone()
    }

    private func handle(_ events: [AIAnalysis.Event]) {
        for event in events {
            lock.withLock {
                switch event {
                case .text(let piece): streamed += piece
                case .finished(let whole): answer = whole
                case .failed(let message): failure = message
                }
            }
            onEvent(event)
        }
    }

    /// Resumes once the tool has exited and its output has been read to the end.
    private func finishIfDone() {
        let ready = lock.withLock { () -> (CheckedContinuation<String, Error>, Result<String, Error>)? in
            guard exited, outputDone, let cont = continuation else { return nil }
            continuation = nil
            if cancelled { return (cont, .failure(CancellationError())) }
            if timedOut { return (cont, .failure(AIRunner.Failure.timedOut)) }
            if let failure { return (cont, .failure(AIRunner.Failure.failed(failure))) }
            if let answer, !answer.isEmpty { return (cont, .success(answer)) }
            if !streamed.isEmpty, process.terminationStatus == 0 { return (cont, .success(streamed)) }
            let stderr = String(decoding: errorText, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let why = stderr.isEmpty ? "Claude Code stopped without answering (exit code \(process.terminationStatus))."
                                     : String(stderr.suffix(600))
            return (cont, .failure(AIRunner.Failure.failed(why)))
        }
        if let (cont, outcome) = ready { cont.resume(with: outcome) }
    }
}
