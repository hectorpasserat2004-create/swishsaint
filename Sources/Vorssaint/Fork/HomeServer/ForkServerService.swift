// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Nans MATTIA

import Foundation

/// Looks at the home server over SSH, only while something shows it (the
/// island tab, the settings page) and never once the switch is off; reads
/// an app's card while it is open, and runs what its buttons ask.
final class ForkServerService: ObservableObject {
    static let shared = ForkServerService()

    @Published private(set) var snapshot: ForkServerSnapshot?
    /// Why the last look failed; `snapshot` is then what was known before.
    @Published private(set) var failure: ForkServerFailure?
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastUpdated: Date?

    /// The open card's containers, by name.
    @Published private(set) var details: [String: ForkServerDetail] = [:]
    @Published private(set) var detailsFailure: ForkServerFailure?
    @Published private(set) var isLoadingDetails = false
    /// The container a button is working on.
    @Published private(set) var acting: String?
    /// The container whose last button did not go through.
    @Published private(set) var actionFailed: String?
    /// The name a browser reaches the server by (`ssh -G`).
    @Published private(set) var webHost: String?

    private var timer: Timer?
    private var runs: [ForkServerRun] = []
    /// Whose state `snapshot` is: another address shows nothing of it.
    private var snapshotAddress: String?
    /// What an answer must still match to be kept: the switch or the
    /// address moved while it was on its way.
    private var generation = 0
    private var lastAttempt: Date?
    private var viewers = 0
    private var detailNames: [String] = []
    /// Which details read is the latest: an older one changes nothing.
    private var detailsToken = 0
    /// Asked for while one was on its way (after a button): read again then.
    private var refreshAgain = false
    private var detailsAgain = false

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
        if !detailNames.isEmpty { loadDetails() }
    }

    /// Another server: what is shown is no longer its state.
    func addressDidChange() {
        precondition(Thread.isMainThread)
        forget()
        refreshIfDue()
    }

    // MARK: An app's card

    func openDetails(of app: ForkServerSnapshot.App) {
        precondition(Thread.isMainThread)
        // A name the scripts would refuse is left out, never the whole card.
        detailNames = app.containers.map(\.name).filter(ForkServerCommand.isSafeName)
        details = [:]
        detailsFailure = detailNames.isEmpty ? .unreadable : nil
        actionFailed = nil
        detailsToken += 1
        isLoadingDetails = false
        loadDetails()
        loadWebHost()
    }

    func closeDetails() {
        precondition(Thread.isMainThread)
        detailNames = []
        details = [:]
        detailsFailure = nil
        detailsToken += 1
        isLoadingDetails = false
        detailsAgain = false
    }

    /// Restart, stop or start one container, then look again.
    func perform(_ action: ForkServerAction, on name: String) {
        precondition(Thread.isMainThread)
        guard isEnabled, acting == nil, let address,
              let script = ForkServerCommand.actionScript(action, name: name) else { return }
        acting = name
        actionFailed = nil
        run(script, address: address, timeout: ForkServerCommand.actionTimeout) { [weak self] raw in
            guard let self else { return }
            self.acting = nil
            // Past the wait, Docker is often still at it: look again rather
            // than call it a failure.
            if raw.status != 0, !raw.timedOut { self.actionFailed = name }
            self.lookAgain()
        }
    }

    /// After a button: the state it left, even if a look was on its way.
    private func lookAgain() {
        if isRefreshing { refreshAgain = true } else { refresh() }
        guard !detailNames.isEmpty else { return }
        if isLoadingDetails { detailsAgain = true } else { loadDetails() }
    }

    private func loadDetails() {
        guard isEnabled, !isLoadingDetails, let address,
              let script = ForkServerCommand.detailsScript(names: detailNames) else { return }
        isLoadingDetails = true
        detailsAgain = false
        let token = detailsToken
        run(script, address: address, timeout: ForkServerCommand.timeout) { [weak self] raw in
            guard let self, self.detailsToken == token else { return }
            self.isLoadingDetails = false
            defer { if self.detailsAgain { self.loadDetails() } }
            let found = raw.status == 0 && !raw.timedOut ? ForkServerParser.details(from: raw.output) : [:]
            if found.isEmpty {
                self.detailsFailure = ForkServerParser.failure(status: raw.status, error: raw.error, timedOut: raw.timedOut)
            } else {
                self.details = found
                self.detailsFailure = nil
            }
        }
    }

    /// Local only: what ssh's own config makes of the address.
    private func loadWebHost() {
        guard let address else { return }
        let fallback = ForkServerCommand.host(of: address)
        guard webHost == nil else { return }
        let generation = generation
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let raw = ForkServerRun().start(arguments: ["-G", "--", address], script: "", timeout: 5)
            let host = raw.flatMap { ForkServerCommand.hostname(fromConfig: $0.output) } ?? fallback
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                self.webHost = host
            }
        }
    }

    // MARK: Looking

    private func forget() {
        generation += 1
        runs.forEach { $0.cancel() }
        runs = []
        snapshotAddress = nil
        timer?.invalidate()
        timer = nil
        isRefreshing = false
        snapshot = nil
        failure = nil
        lastUpdated = nil
        lastAttempt = nil
        closeDetails()
        acting = nil
        actionFailed = nil
        webHost = nil
        refreshAgain = false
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
        refreshAgain = false
        lastAttempt = Date()
        run(ForkServerCommand.script, address: address, timeout: ForkServerCommand.timeout) { [weak self] raw in
            guard let self else { return }
            self.isRefreshing = false
            if raw.status == 0, !raw.timedOut, let snapshot = ForkServerParser.snapshot(from: raw.output) {
                self.snapshot = snapshot
                self.snapshotAddress = address
                self.failure = nil
                self.lastUpdated = Date()
            } else {
                self.failure = ForkServerParser.failure(status: raw.status, error: raw.error, timedOut: raw.timedOut)
            }
            if self.refreshAgain { self.refresh() } else if self.isEnabled, self.viewers > 0 {
                self.schedule(after: self.interval)
            }
        }
    }

    /// One ssh off the main thread; `done` runs on the main thread, only if
    /// nothing was forgotten meanwhile.
    private func run(_ script: String, address: String, timeout: TimeInterval,
                     done: @escaping (ForkServerRun.Raw) -> Void) {
        let generation = generation
        let run = ForkServerRun()
        runs.append(run)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let raw = run.start(arguments: ForkServerCommand.arguments(address: address), script: script, timeout: timeout)
            DispatchQueue.main.async {
                guard let self, self.generation == generation, let raw else { return }
                self.runs.removeAll { $0 === run }
                done(raw)
            }
        }
    }
}

/// One `ssh`, started off the main thread. Cancelled before it starts, it
/// never starts; cancelled while it runs, it is stopped.
final class ForkServerRun: @unchecked Sendable {
    struct Raw {
        let status: Int32
        let output: String
        let error: String
        let timedOut: Bool
    }

    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        if process?.isRunning == true { process?.terminate() }
    }

    /// Nil when cancelled. Its answer is read while it runs (a full pipe
    /// would block it), and it is stopped after `timeout`.
    func start(arguments: [String], script: String, timeout: TimeInterval) -> Raw? {
        let process = Process()
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: ForkServerCommand.executable)
        process.arguments = arguments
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
        do { try process.run() } catch {
            lock.unlock()
            return Raw(status: 255, output: "", error: "", timedOut: false)
        }
        self.process = process
        lock.unlock()
        if !script.isEmpty { try? input.fileHandleForWriting.write(contentsOf: Data(script.utf8)) }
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
        let timedOut = done.wait(timeout: .now() + timeout) == .timedOut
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
        return Raw(status: process.terminationStatus, output: String(decoding: out.data, as: UTF8.self),
                   error: String(decoding: err.data, as: UTF8.self), timedOut: timedOut)
    }
}

/// What a reading thread got, read once it is done (or given up on).
private final class ForkServerBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Data()
    var data: Data { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ data: Data) { lock.lock(); value = data; lock.unlock() }
}
