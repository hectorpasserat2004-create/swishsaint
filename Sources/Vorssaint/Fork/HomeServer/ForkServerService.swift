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
    private var process: Process?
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
        // Not launched yet, it would throw; its answer is dropped anyway.
        if process?.isRunning == true { process?.terminate() }
        process = nil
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
        timer?.invalidate()
        timer = nil
        isRefreshing = true
        lastAttempt = Date()
        let generation = generation
        let process = Process()
        self.process = process
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Self.run(process, address: address)
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                self.process = nil
                self.finish(result)
            }
        }
    }

    private func finish(_ result: Result<ForkServerSnapshot, ForkServerFailure>) {
        isRefreshing = false
        switch result {
        case .success(let snapshot):
            self.snapshot = snapshot
            failure = nil
            lastUpdated = Date()
        case .failure(let failure):
            self.failure = failure
        }
        if isEnabled, viewers > 0 { schedule(after: interval) }
    }

    /// Off the main thread: one `ssh`, its answer read while it runs (a full
    /// pipe would block it), stopped after `ForkServerCommand.timeout`.
    private static func run(_ process: Process, address: String) -> Result<ForkServerSnapshot, ForkServerFailure> {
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
        do { try process.run() } catch { return .failure(.unreachable) }
        try? input.fileHandleForWriting.write(contentsOf: Data(ForkServerCommand.script.utf8))
        try? input.fileHandleForWriting.close()

        var out = Data(), err = Data()
        let reading = DispatchGroup()
        reading.enter()
        DispatchQueue.global(qos: .utility).async {
            out = output.fileHandleForReading.readDataToEndOfFile()
            reading.leave()
        }
        reading.enter()
        DispatchQueue.global(qos: .utility).async {
            err = errors.fileHandleForReading.readDataToEndOfFile()
            reading.leave()
        }
        let timedOut = done.wait(timeout: .now() + ForkServerCommand.timeout) == .timedOut
        if timedOut {
            process.terminate()
            done.wait()
        }
        reading.wait()

        let status = process.terminationStatus
        if !timedOut, status == 0, let snapshot = ForkServerParser.snapshot(from: String(decoding: out, as: UTF8.self)) {
            return .success(snapshot)
        }
        return .failure(ForkServerParser.failure(status: status, error: String(decoding: err, as: UTF8.self),
                                                 timedOut: timedOut))
    }
}
