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

// MARK: - An app's card and its buttons

/// What a container can be asked to do from its card.
enum ForkServerAction: String, CaseIterable {
    case restart, stop, start

    /// Stopping or restarting cuts the app off for whoever uses it: the
    /// button asks twice.
    var asksFirst: Bool { self != .start }
}

/// A container's card: since when, how often it restarted on its own,
/// what it uses, what it runs and where it answers.
struct ForkServerDetail: Equatable {
    let name: String
    let startedAt: Date?
    let restarts: Int
    /// `ghcr.io/immich-app/immich-server:v4` → `immich-server:v4`.
    let image: String
    let imageCreated: Date?
    /// Host ports published, each one a page to open when nothing better is known.
    let ports: [Int]
    /// Its pages as the server's own dashboard knows them (Homepage), behind
    /// a reverse proxy too.
    var links: [URL] = []
    var cpu: Double? = nil
    /// Bytes.
    var memory: Double? = nil
}

extension ForkServerCommand {
    static let actionTimeout: TimeInterval = 45

    /// A name the server gave, checked again before it goes in a script:
    /// letters, digits, `_`, `.`, `-`, never a leading `-`.
    static func isSafeName(_ name: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return !name.isEmpty && name.utf8.count <= 128 && !name.hasPrefix("-")
            && name.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func quoted(_ names: [String]) -> String? {
        guard !names.isEmpty, names.allSatisfy(isSafeName) else { return nil }
        return names.map { "'\($0)'" }.joined(separator: " ")
    }

    /// Reads only: each container's start, restarts, image, ports and
    /// Homepage label, its image's date, the pages the server's Homepage
    /// lists, then one reading of what it uses (about two seconds).
    static func detailsScript(names: [String]) -> String? {
        guard let list = quoted(names) else { return nil }
        let info = "{{.Name}}\t{{.State.StartedAt}}\t{{.RestartCount}}\t{{.Config.Image}}\t{{.Image}}\t"
            + "{{range $p, $c := .NetworkSettings.Ports}}{{if $c}}{{$p}}={{(index $c 0).HostIp}}={{(index $c 0).HostPort}} {{end}}{{end}}"
            + "\t{{index .Config.Labels \"homepage.href\"}}"
        return """
        docker inspect --format '\(info)' \(list) 2>/dev/null | sed 's/^/info=/'
        hp=$(docker ps --format '{{.Names}} {{.Image}}' 2>/dev/null | awk 'index($2, "gethomepage/homepage") { print $1; exit }')
        if [ -n "$hp" ]; then
          dir=$(docker inspect --format '{{range .Mounts}}{{if eq .Destination "/app/config"}}{{.Source}}{{end}}{{end}}' "$hp" 2>/dev/null)
          [ -n "$dir" ] && [ -r "$dir/services.yaml" ] && head -n 500 "$dir/services.yaml" | sed 's/^/hp=/'
        fi
        docker image inspect --format 'image={{.Id}}\t{{.Created}}' $(docker inspect --format '{{.Image}}' \(list) 2>/dev/null) 2>/dev/null
        docker stats --no-stream --format 'stat={{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}' \(list) 2>/dev/null
        exit 0

        """
    }

    static func actionScript(_ action: ForkServerAction, name: String) -> String? {
        guard let target = quoted([name]) else { return nil }
        return "docker \(action.rawValue) \(target) >/dev/null\n"
    }

    /// `ssh -G` prints the options it would use: the name a browser can
    /// reach, also when the address is a `Host` alias.
    static func hostname(fromConfig output: String) -> String? {
        for line in output.split(whereSeparator: \.isNewline) where line.hasPrefix("hostname ") {
            let name = line.dropFirst("hostname ".count).trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? nil : name
        }
        return nil
    }

    /// The host of `user@host`.
    static func host(of address: String) -> String {
        address.split(separator: "@").last.map(String.init) ?? address
    }

    static func webURL(host: String, port: Int) -> URL? {
        guard (1...65_535).contains(port) else { return nil }
        let bracketed = host.contains(":") ? "[\(host)]" : host
        return URL(string: port == 443 ? "https://\(bracketed)" : "http://\(bracketed):\(port)")
    }

    /// A page the server named: only a web page, never another scheme.
    static func pageURL(_ value: String) -> URL? {
        guard let url = URL(string: value.trimmingCharacters(in: .whitespaces)),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    /// What a page button says: its port, or its host.
    static func pageLabel(_ url: URL) -> String {
        url.port.map { ":\($0)" } ?? url.host ?? url.absoluteString
    }
}

extension ForkServerParser {
    static func details(from output: String) -> [String: ForkServerDetail] {
        var images: [String: Date] = [:]
        var stats: [String: (Double?, Double?)] = [:]
        var infos: [[String]] = []
        var homepage: [Substring] = []
        for line in output.split(whereSeparator: \.isNewline) {
            guard let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals]
            let fields = line[line.index(after: equals)...].split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            switch key {
            case "info" where fields.count >= 5: infos.append(fields)
            case "hp": homepage.append(line[line.index(after: equals)...])
            case "image" where fields.count >= 2: images[fields[0]] = date(fields[1])
            case "stat" where fields.count >= 3:
                stats[fields[0]] = (percent(fields[1]), bytes(fields[2].split(separator: "/").first.map(String.init) ?? ""))
            default: continue
            }
        }
        let pages = homepageLinks(homepage)
        var result: [String: ForkServerDetail] = [:]
        for fields in infos {
            let name = fields[0].hasPrefix("/") ? String(fields[0].dropFirst()) : fields[0]
            guard !name.isEmpty else { continue }
            let ports = fields.count > 5 ? Array(Set(fields[5].split(separator: " ").compactMap(webPort))).sorted() : []
            let started = date(fields[1])
            var detail = ForkServerDetail(name: name,
                                          // Docker writes year 1 for a container never started.
                                          startedAt: started.flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil },
                                          restarts: Int(fields[2]) ?? 0, image: shortImage(fields[3]),
                                          imageCreated: images[fields[4]], ports: ports)
            if let stat = stats[name] { detail.cpu = stat.0; detail.memory = stat.1 }
            let label = fields.count > 6 ? ForkServerCommand.pageURL(fields[6]) : nil
            for url in [label].compactMap({ $0 }) + (pages[name] ?? []) where !detail.links.contains(url) {
                detail.links.append(url)
            }
            result[name] = detail
        }
        return result
    }

    /// Homepage's `services.yaml`: each service with both an `href` and a
    /// `container`, by container. Read line by line: a new list item starts
    /// a new service.
    static func homepageLinks(_ lines: [Substring]) -> [String: [URL]] {
        var result: [String: [URL]] = [:]
        var href: URL?
        var container: String?
        func flush() {
            if let href, let container, !(result[container]?.contains(href) ?? false) {
                result[container, default: []].append(href)
            }
            href = nil
            container = nil
        }
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("- ") || line == "-" {
                flush()
            } else if let value = yamlValue(line, key: "href") {
                href = ForkServerCommand.pageURL(value)
            } else if let value = yamlValue(line, key: "container") {
                container = value.isEmpty ? nil : value
            }
        }
        flush()
        return result
    }

    /// `href: "https://x" # note` → `https://x`.
    static func yamlValue(_ line: String, key: String) -> String? {
        guard line.hasPrefix(key + ":") else { return nil }
        var value = line.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
        if let quote = value.first, quote == "\"" || quote == "'" {
            let rest = value.dropFirst()
            value = rest.firstIndex(of: quote).map { String(rest[..<$0]) } ?? String(rest)
        } else if let comment = value.range(of: " #") {
            value = value[..<comment.lowerBound].trimmingCharacters(in: .whitespaces)
        }
        return value
    }

    /// `8080/tcp=0.0.0.0=3000` → 3000: a page a browser elsewhere can open,
    /// so TCP only and never a port the server keeps to itself.
    static func webPort(_ value: Substring) -> Int? {
        let parts = value.split(separator: "=", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].hasSuffix("/tcp"), let port = Int(parts[2]) else { return nil }
        let ip = parts[1]
        guard !ip.hasPrefix("127."), ip != "::1", ip != "localhost" else { return nil }
        return port
    }

    /// RFC 3339 with or without nanoseconds.
    static func date(_ value: String) -> Date? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard let t = trimmed.firstIndex(of: "T") else { return nil }
        var text = trimmed
        if let dot = trimmed[t...].firstIndex(of: ".") {
            let zone = trimmed[dot...].firstIndex { $0 == "Z" || $0 == "+" || $0 == "-" } ?? trimmed.endIndex
            text = String(trimmed[..<dot]) + String(trimmed[zone...])
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    /// `0.83%` → 0.0083.
    static func percent(_ value: String) -> Double? {
        let number = value.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "")
        return Double(number).map { max(0, $0 / 100) }
    }

    /// `549.9MiB` → bytes; Docker writes binary (KiB…) and decimal (kB…) units.
    static func bytes(_ value: String) -> Double? {
        let text = value.trimmingCharacters(in: .whitespaces)
        let units: [(String, Double)] = [("TiB", 1_099_511_627_776), ("GiB", 1_073_741_824), ("MiB", 1_048_576),
                                         ("KiB", 1_024), ("TB", 1e12), ("GB", 1e9), ("MB", 1e6), ("kB", 1e3), ("B", 1)]
        for (unit, factor) in units where text.hasSuffix(unit) {
            return Double(text.dropLast(unit.count)).map { $0 * factor }
        }
        return nil
    }

    /// Drops the registry, the owner and a pinned digest: what the app is,
    /// and its tag.
    static func shortImage(_ image: String) -> String {
        let pinned = image.split(separator: "@").first.map(String.init) ?? image
        return pinned.split(separator: "/").last.map(String.init) ?? pinned
    }
}
