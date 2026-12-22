// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Nans MATTIA

import Foundation

/// Looks at the home server over SSH, only while something shows it (the
/// island page, the settings page) and never once the switch is off.
final class ForkServerService: ObservableObject {
    static let shared = ForkServerService()

    @Published private(set) var snapshot: ForkServerSnapshot?
    /// Why the last look failed; `snapshot` is then what was known before.
    @Published private(set) var failure: ForkServerFailure?
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastUpdated: Date?

    private var timer: Timer?
    private var running: ForkServerRun?
    /// Whose state `snapshot` is: another address shows nothing of it.
    private var snapshotAddress: String?
    /// What an answer must still match to be kept: the switch or the
    /// address moved while it was on its way.
    private var generation = 0
    private var lastAttempt: Date?
    private var viewers = 0

    private init() {}

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: ForkDefaultsKey.homeServerEnabled) }
    var address: String? { ForkServerAddress.current() }

    /// The switch moved: off, nothing runs and nothing stays.
    func sync() {
        precondition(Thread.isMainThread)
        if isEnabled { refreshIfDue() } else { forget() }
    }

    func viewDidAppear() {
        precondition(Thread.isMainThread)
        viewers += 1
        refreshIfDue()
    }

    func viewDidDisappear() {
        precondition(Thread.isMainThread)
        viewers = max(0, viewers - 1)
        guard viewers == 0 else { return }
        timer?.invalidate()
        timer = nil
    }

    /// Asked for by hand (Refresh, Test Connection).
    func refreshNow() {
        precondition(Thread.isMainThread)
        guard lastAttempt.map({ Date().timeIntervalSince($0) >= 2 }) ?? true else { return }
        refresh()
    }

    /// Another server: what is shown is no longer its state.
    func addressDidChange() {
        precondition(Thread.isMainThread)
        forget()
        refreshIfDue()
    }

    private func forget() {
        generation += 1
        running?.cancel()
        running = nil
        snapshotAddress = nil
        timer?.invalidate()
        timer = nil
        isRefreshing = false
        snapshot = nil
        failure = nil
        lastUpdated = nil
        lastAttempt = nil
    }

    private var interval: TimeInterval { ForkServerRules.interval(failing: failure != nil) }

    /// Opening the page again and again must not knock each time.
    private func refreshIfDue() {
        guard isEnabled, viewers > 0, !isRefreshing, address != nil else { return }
        let since = lastAttempt.map { Date().timeIntervalSince($0) } ?? .infinity
        if since >= ForkServerRules.fresh { refresh() } else { schedule(after: interval - since) }
    }

    private func schedule(after delay: TimeInterval) {
        timer?.invalidate()
        let timer = Timer(timeInterval: max(1, delay), repeats: false) { [weak self] _ in self?.refresh() }
        timer.tolerance = delay / 10
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func refresh() {
        guard isEnabled, !isRefreshing, let address else { return }
        // Changed behind the page's back (a restored backup): start afresh.
        if snapshotAddress != nil, snapshotAddress != address { forget() }
        timer?.invalidate()
        timer = nil
        isRefreshing = true
        lastAttempt = Date()
        let generation = generation
        let run = ForkServerRun()
        running = run
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = run.start(address: address)
            DispatchQueue.main.async {
                guard let self, self.generation == generation, let result else { return }
                self.running = nil
                self.finish(result, address: address)
            }
        }
    }

    private func finish(_ result: Result<ForkServerSnapshot, ForkServerFailure>, address: String) {
        isRefreshing = false
        switch result {
        case .success(let snapshot):
            self.snapshot = snapshot
            snapshotAddress = address
            failure = nil
            lastUpdated = Date()
        case .failure(let failure):
            self.failure = failure
        }
        if isEnabled, viewers > 0 { schedule(after: interval) }
    }
}

/// One look, started off the main thread. Cancelled before it starts, it
/// never starts; cancelled while it runs, ssh is stopped.
final class ForkServerRun: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        if process?.isRunning == true { process?.terminate() }
    }

    /// Nil when cancelled. One `ssh`, its answer read while it runs (a full
    /// pipe would block it), stopped after `ForkServerCommand.timeout`.
    func start(address: String) -> Result<ForkServerSnapshot, ForkServerFailure>? {
        let process = Process()
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: ForkServerCommand.executable)
        process.arguments = ForkServerCommand.arguments(address: address)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        // An ssh that quit early makes the write an error, never a SIGPIPE
        // that ends the app.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        lock.lock()
        guard !cancelled else { lock.unlock(); return nil }
        do { try process.run() } catch { lock.unlock(); return .failure(.unreachable) }
        self.process = process
        lock.unlock()
        try? input.fileHandleForWriting.write(contentsOf: Data(ForkServerCommand.script.utf8))
        try? input.fileHandleForWriting.close()

        let out = ForkServerBuffer(), err = ForkServerBuffer()
        let reading = DispatchGroup()
        for (pipe, buffer) in [(output, out), (errors, err)] {
            reading.enter()
            DispatchQueue.global(qos: .utility).async {
                buffer.set(pipe.fileHandleForReading.readDataToEndOfFile())
                reading.leave()
            }
        }
        let timedOut = done.wait(timeout: .now() + ForkServerCommand.timeout) == .timedOut
        if timedOut {
            process.terminate()
            done.wait()
        }
        // A child that kept the pipes open must not hold the page forever.
        _ = reading.wait(timeout: .now() + 2)

        lock.lock()
        let wasCancelled = cancelled
        lock.unlock()
        guard !wasCancelled else { return nil }
        let status = process.terminationStatus
        if !timedOut, status == 0, let snapshot = ForkServerParser.snapshot(from: String(decoding: out.data, as: UTF8.self)) {
            return .success(snapshot)
        }
        return .failure(ForkServerParser.failure(status: status, error: String(decoding: err.data, as: UTF8.self),
                                                 timedOut: timedOut))
    }
}

/// What a reading thread got, read once it is done (or given up on).
private final class ForkServerBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Data()
    var data: Data { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ data: Data) { lock.lock(); value = data; lock.unlock() }
}
