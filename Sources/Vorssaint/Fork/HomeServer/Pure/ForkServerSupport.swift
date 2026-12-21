// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Nans MATTIA

import Foundation

extension ForkDefaultsKey {
    static let homeServerEnabled = "fork.homeServer.enabled"
    /// `user@host` (or a `Host` alias of ~/.ssh/config), reached with the
    /// person's own SSH key: the app keeps no password.
    static let homeServerAddress = "fork.homeServer.address"
}

enum ForkServerDefaults {
    static let registered: [String: Any] = [
        ForkDefaultsKey.homeServerEnabled: false,
        ForkDefaultsKey.homeServerAddress: "",
    ]
}

/// What the person typed, made safe to hand to `ssh`.
enum ForkServerAddress {
    /// `[user@]host`, letters, digits, `.`, `_`, `-` only, never starting
    /// with `-` (ssh would read an option). Nil when it is not one.
    static func parse(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= 255 else { return nil }
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return parts.allSatisfy { part in
            !part.isEmpty && !part.hasPrefix("-")
                && part.unicodeScalars.allSatisfy { allowed.contains($0) }
        } ? value : nil
    }

    static func current(in defaults: UserDefaults = .standard) -> String? {
        parse(defaults.string(forKey: ForkDefaultsKey.homeServerAddress))
    }
}

/// How `ssh` is called: never a prompt (the island cannot answer one), a
/// short wait for a server that is off, and a fixed script read on stdin,
/// so nothing the person typed ever reaches the server's shell.
enum ForkServerCommand {
    static let executable = "/usr/bin/ssh"
    static let timeout: TimeInterval = 15

    static func arguments(address: String) -> [String] {
        // No shared master connection or forwarding from ~/.ssh/config: one
        // short-lived ssh that closes everything it opened.
        ["-o", "BatchMode=yes", "-o", "ConnectTimeout=5",
         "-o", "ControlMaster=no", "-o", "ControlPath=none", "-o", "ClearAllForwardings=yes",
         "-o", "ServerAliveInterval=5", "-o", "ServerAliveCountMax=1",
         "-T", "--", address, "sh -s"]
    }

    /// Reads only: who it is, since when, the processor twice half a second
    /// apart, memory, the system disk and the containers.
    static let script = """
    echo "host=$(hostname)"
    echo "uptime=$(cat /proc/uptime)"
    echo "cpu1=$(head -n 1 /proc/stat)"
    sleep 0.5
    echo "cpu2=$(head -n 1 /proc/stat)"
    awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2} END {print "mem=" t " " a}' /proc/meminfo
    df -Pk / | awk 'NR==2 {print "disk=" $2 " " $3}'
    if command -v docker >/dev/null 2>&1; then
      if out=$(docker ps -a --format '{{.Names}}\t{{.State}}\t{{.Status}}\t{{.Label "com.docker.compose.project"}}' 2>/dev/null); then
        echo "docker=ok"
        printf '%s\\n' "$out" | sed '/^$/d; s/^/ctr=/'
      else
        echo "docker=denied"
      fi
    else
      echo "docker=missing"
    fi

    """
}

/// What one look at the server found.
struct ForkServerSnapshot: Equatable {
    struct Usage: Equatable {
        /// Bytes.
        let used: Double
        let total: Double
        var fraction: Double { total > 0 ? min(1, max(0, used / total)) : 0 }
    }

    struct Container: Equatable, Identifiable {
        enum State: Equatable {
            case running, stopped, restarting, paused, starting, other
        }
        enum Health: Equatable { case healthy, unhealthy, starting }

        let name: String
        let state: State
        let health: Health?
        /// Its Docker Compose project: the app it is a part of.
        var project: String? = nil
        var id: String { name }
        /// Something the person would want to know about.
        var needsAttention: Bool { state != .running || health == .unhealthy }
    }

    enum Docker: Equatable {
        case listed([Container])
        /// The account cannot talk to Docker (not in the `docker` group).
        case denied
        case missing
    }

    let hostname: String
    let uptime: TimeInterval
    /// 0…1, nil when the two readings could not be compared.
    let cpu: Double?
    let memory: Usage?
    let disk: Usage?
    let docker: Docker

    var containers: [Container] {
        if case .listed(let list) = docker { return list }
        return []
    }

    /// The containers of one Compose project (or one alone): what a person
    /// calls an app, « immich » rather than its four parts.
    struct App: Equatable, Identifiable {
        let name: String
        let containers: [Container]
        var id: String { name }
        var running: Int { containers.filter { !$0.needsAttention }.count }
        /// The first part that needs a look, which the app's tile names.
        var trouble: Container? { containers.first(where: \.needsAttention) }
    }

    /// What needs a look first, then by name.
    var apps: [App] {
        let groups = Dictionary(grouping: containers) { container in
            container.project.flatMap { $0.isEmpty ? nil : $0 } ?? container.name
        }
        return groups.map { App(name: $0.key, containers: $0.value) }.sorted { a, b in
            if (a.trouble != nil) != (b.trouble != nil) { return a.trouble != nil }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// « 9/9 »: the containers running over all of them.
    var runningSummary: String {
        "\(containers.filter { !$0.needsAttention }.count)/\(containers.count)"
    }
}

/// Why a look failed, in what the person can do about it.
enum ForkServerFailure: Error, Equatable {
    /// Off, away from home, wrong name: nothing answered.
    case unreachable
    /// The server refused the key (or the key wants a passphrase).
    case refused
    /// The server was never accepted from the Terminal.
    case unknownHost
    /// The server's identity changed since it was accepted.
    case hostChanged
    /// It answered something else.
    case unreadable
}

enum ForkServerParser {
    static func snapshot(from output: String) -> ForkServerSnapshot? {
        var values: [String: String] = [:]
        var containers: [ForkServerSnapshot.Container] = []
        for line in output.split(whereSeparator: \.isNewline) {
            guard let equals = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<equals])
            let value = String(line[line.index(after: equals)...])
            if key == "ctr" {
                if let container = container(value) { containers.append(container) }
            } else if values[key] == nil {
                values[key] = value
            }
        }
        guard let hostname = values["host"]?.trimmingCharacters(in: .whitespaces), !hostname.isEmpty,
              let uptime = values["uptime"]?.split(separator: " ").first.flatMap({ Double($0) })
        else { return nil }
        let docker: ForkServerSnapshot.Docker
        switch values["docker"] {
        case "ok": docker = .listed(containers.sorted(by: order))
        case "denied": docker = .denied
        default: docker = .missing
        }
        return ForkServerSnapshot(hostname: hostname, uptime: uptime,
                                  cpu: cpu(values["cpu1"], values["cpu2"]),
                                  memory: memory(values["mem"]), disk: disk(values["disk"]), docker: docker)
    }

    /// Two `cpu …` lines of /proc/stat: the share of time not idle between them.
    static func cpu(_ first: String?, _ second: String?) -> Double? {
        guard let a = ticks(first), let b = ticks(second) else { return nil }
        let total = b.total - a.total
        guard total > 0 else { return nil }
        return min(1, max(0, 1 - (b.idle - a.idle) / total))
    }

    private static func ticks(_ line: String?) -> (total: Double, idle: Double)? {
        guard let fields = line?.split(separator: " "), fields.first == "cpu" else { return nil }
        let numbers = fields.dropFirst().prefix(8).compactMap { Double($0) }
        guard numbers.count >= 5 else { return nil }
        return (numbers.reduce(0, +), numbers[3] + numbers[4])
    }

    /// `MemTotal MemAvailable`, in kB.
    private static func memory(_ value: String?) -> ForkServerSnapshot.Usage? {
        guard let numbers = kilobytes(value), numbers.count == 2, numbers[0] > 0 else { return nil }
        return .init(used: (numbers[0] - min(numbers[0], numbers[1])) * 1024, total: numbers[0] * 1024)
    }

    /// `size used` of `/`, in 1 kB blocks.
    private static func disk(_ value: String?) -> ForkServerSnapshot.Usage? {
        guard let numbers = kilobytes(value), numbers.count == 2, numbers[0] > 0 else { return nil }
        return .init(used: numbers[1] * 1024, total: numbers[0] * 1024)
    }

    private static func kilobytes(_ value: String?) -> [Double]? {
        value.map { $0.split(separator: " ").compactMap { Double($0) } }
    }

    /// `name<TAB>state<TAB>status`, as `docker ps --format` writes it.
    static func container(_ value: String) -> ForkServerSnapshot.Container? {
        let fields = value.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 2, !fields[0].isEmpty else { return nil }
        let status = fields.count > 2 ? fields[2].lowercased() : ""
        let state: ForkServerSnapshot.Container.State
        switch fields[1].lowercased() {
        case "running": state = .running
        case "exited", "dead": state = .stopped
        case "restarting": state = .restarting
        case "paused": state = .paused
        case "created": state = .starting
        default: state = .other
        }
        let health: ForkServerSnapshot.Container.Health?
        if status.contains("(unhealthy)") { health = .unhealthy }
        else if status.contains("(healthy)") { health = .healthy }
        else if status.contains("health: starting") { health = .starting }
        else { health = nil }
        let project = fields.count > 3 ? fields[3].trimmingCharacters(in: .whitespaces) : ""
        return .init(name: fields[0], state: state, health: health, project: project.isEmpty ? nil : project)
    }

    /// What needs a look first, then by name.
    private static func order(_ a: ForkServerSnapshot.Container, _ b: ForkServerSnapshot.Container) -> Bool {
        if a.needsAttention != b.needsAttention { return a.needsAttention }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    /// `ssh` exits with 255 when it could not get in; what it wrote says why.
    static func failure(status: Int32, error: String, timedOut: Bool) -> ForkServerFailure {
        if timedOut { return .unreachable }
        guard status == 255 else { return .unreadable }
        let text = error.lowercased()
        if text.contains("remote host identification has changed") { return .hostChanged }
        if text.contains("host key verification failed") || text.contains("host key is known") { return .unknownHost }
        if text.contains("permission denied") || text.contains("too many authentication failures") { return .refused }
        return .unreachable
    }
}

/// How often to look: often while the page is open, a little less when the
/// last look failed (a server that is off stays off for a while).
enum ForkServerRules {
    static let interval: TimeInterval = 15
    static let failingInterval: TimeInterval = 30
    /// Opening the page again within this asks nothing new.
    static let fresh: TimeInterval = 5

    static func interval(failing: Bool) -> TimeInterval { failing ? failingInterval : interval }

    /// 0…1 → « 42 % » in the person's language.
    static func percent(_ fraction: Double, locale: Locale) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// « 3 d 4 h », « 2 h 5 min »: two units at most.
    static func duration(_ seconds: TimeInterval, locale: Locale) -> String {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        formatter.allowedUnits = seconds >= 86_400 ? [.day, .hour] : seconds >= 3_600 ? [.hour, .minute] : [.minute]
        return formatter.string(from: max(60, seconds)) ?? ""
    }
}

extension ForkServerStrings {
    func message(_ failure: ForkServerFailure) -> String {
        switch failure {
        case .unreachable: return unreachable
        case .refused: return refused
        case .unknownHost: return unknownHost
        case .hostChanged: return hostChanged
        case .unreadable: return unreadable
        }
    }

    func state(_ container: ForkServerSnapshot.Container) -> String {
        if container.health == .unhealthy { return unhealthy }
        switch container.state {
        case .running: return container.health == .starting ? starting : running
        case .stopped: return stopped
        case .restarting: return restarting
        case .paused: return paused
        case .starting: return starting
        case .other: return other
        }
    }
}
