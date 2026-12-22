// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Nans MATTIA

import Foundation

enum ForkServerTests {
    static func run(_ suite: TestSuite) {
        address(suite)
        command(suite)
        parsing(suite)
        failures(suite)
        card(suite)
        strings(suite)
    }

    private static func address(_ suite: TestSuite) {
        suite.expect(ForkServerAddress.parse(" bloc@bloc \n") == "bloc@bloc", "an address is trimmed")
        suite.expect(ForkServerAddress.parse("192.168.1.68") == "192.168.1.68", "a bare host is an address")
        suite.expect(ForkServerAddress.parse("my_user@home-server.local") == "my_user@home-server.local",
                     "underscores, dashes and dots are allowed")
        for bad in ["", "   ", "-oProxyCommand=x", "bloc@-oProxyCommand=x", "a@b@c", "@bloc", "bloc@",
                    "bloc@bloc; rm -rf /", "bloc bloc", "bloc@bloc$(id)", "bloc@bloc\nx", nil] as [String?] {
            suite.expect(ForkServerAddress.parse(bad) == nil, "\(String(describing: bad)) is refused")
        }
    }

    private static func command(_ suite: TestSuite) {
        let arguments = ForkServerCommand.arguments(address: "bloc@bloc")
        suite.expect(arguments.contains("BatchMode=yes"), "ssh never prompts")
        suite.expect(arguments.suffix(3) == ["--", "bloc@bloc", "sh -s"], "options end before the address, the script comes on stdin")
        suite.expect(!ForkServerCommand.script.contains("\\("), "the script interpolates nothing from the app")
    }

    private static let output = """
    host=bloc
    uptime=4321.55 50000.10
    cpu1=cpu  100 0 100 800 0 0 0 0 0 0
    cpu2=cpu  150 0 150 850 50 0 0 0 0 0
    mem=16000000 12000000
    disk=1000000 250000
    docker=ok
    ctr=ollama\trunning\tUp 51 minutes\tia
    ctr=immich_server\trunning\tUp About an hour (healthy)\timmich
    ctr=immich_redis\texited\tExited (1) 2 hours ago\timmich
    ctr=backup\texited\tExited (1) 2 hours ago
    ctr=web\trunning\tUp 3 minutes (unhealthy)\t

    """

    private static func parsing(_ suite: TestSuite) {
        guard let snapshot = ForkServerParser.snapshot(from: output) else {
            suite.expect(false, "a full answer is read")
            return
        }
        suite.expect(snapshot.hostname == "bloc" && abs(snapshot.uptime - 4321.55) < 0.001, "name and uptime")
        // 200 ticks spent, 100 of them idle (idle + iowait): half busy.
        suite.expect(snapshot.cpu.map { abs($0 - 0.5) < 0.001 } == true, "the processor compares two readings")
        suite.expect(snapshot.memory.map { abs($0.fraction - 0.25) < 0.001 } == true, "memory used is total minus available")
        suite.expect(snapshot.disk.map { abs($0.fraction - 0.25) < 0.001 } == true, "disk used over size")
        suite.expect(snapshot.containers.map(\.name) == ["backup", "immich_redis", "web", "immich_server", "ollama"],
                     "what needs a look comes first, then by name")
        suite.expect(snapshot.apps.map(\.name) == ["backup", "immich", "web", "ia"],
                     "containers of one Compose project make one app, the troubled ones first")
        let immich = snapshot.apps.first { $0.name == "immich" }
        suite.expect(immich?.running == 1 && immich?.containers.count == 2 && immich?.trouble?.name == "immich_redis",
                     "an app counts its running parts and names the one that is wrong")
        suite.expect(snapshot.runningSummary == "2/5", "the summary counts every container")
        suite.expect(snapshot.containers.first { $0.name == "web" }?.project == nil, "an empty project is no project")
        suite.expect(snapshot.containers.first?.state == .stopped, "an exited container is stopped")
        suite.expect(snapshot.containers[2].health == .unhealthy && snapshot.containers[2].needsAttention,
                     "an unhealthy one needs a look")
        suite.expect(snapshot.containers[3].health == .healthy && !snapshot.containers[3].needsAttention, "a healthy one does not")

        let denied = ForkServerParser.snapshot(from: "host=a\nuptime=10 1\ndocker=denied\n")
        suite.expect(denied?.docker == .denied && denied?.cpu == nil && denied?.memory == nil, "missing readings stay unknown")
        suite.expect(ForkServerParser.snapshot(from: "host=a\nuptime=10\ndocker=missing\n")?.docker == .missing, "no Docker")
        suite.expect(ForkServerParser.snapshot(from: "Welcome to Ubuntu\n") == nil, "a banner alone is not an answer")
        suite.expect(ForkServerParser.cpu("cpu 1 1 1 1 1", "cpu 1 1 1 1 1") == nil, "no time passed, no reading")
        suite.expect(ForkServerParser.container("name") == nil, "a line without a state is skipped")
    }

    private static func failures(_ suite: TestSuite) {
        typealias P = ForkServerParser
        suite.expect(P.failure(status: 255, error: "ssh: connect to host bloc port 22: Operation timed out", timedOut: false) == .unreachable,
                     "a timeout is unreachable")
        suite.expect(P.failure(status: 255, error: "ssh: Could not resolve hostname bloc", timedOut: false) == .unreachable,
                     "an unknown name is unreachable")
        suite.expect(P.failure(status: 255, error: "bloc@bloc: Permission denied (publickey).", timedOut: false) == .refused,
                     "a refused key")
        suite.expect(P.failure(status: 255, error: "Host key verification failed.", timedOut: false) == .unknownHost,
                     "a server never accepted")
        suite.expect(P.failure(status: 255, error: "WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!\nHost key verification failed.",
                               timedOut: false) == .hostChanged, "a changed identity is told apart")
        suite.expect(P.failure(status: 0, error: "", timedOut: true) == .unreachable, "our own timeout")
        suite.expect(P.failure(status: 1, error: "", timedOut: false) == .unreadable, "the script failed on the server")
    }

    /// What bloc answered on 2026-12-21, trimmed.
    private static let details = """
    info=/immich_server\t2026-12-21T16:02:55.632355482Z\t1\tghcr.io/immich-app/immich-server:v4\tsha256:aa\t2283/tcp=0.0.0.0=2283 2283/tcp=::=2283 53/udp=0.0.0.0=53 5000/tcp=127.0.0.1=5000 
    info=/immich_redis\t2026-12-21T16:02:54.205563484Z\t0\tdocker.io/valkey/valkey:9@sha256:3add\tsha256:bb\t\t
    info=/never\t0001-01-01T00:00:00Z\t0\tbusybox\tsha256:cc\t
    info=/filebrowser\t2026-12-22T12:00:00Z\t0\tfilebrowser/filebrowser:latest\tsha256:dd\t\thttps://files.example
    hp=- Applications:
    hp=    - Photos:
    hp=        icon: immich.png
    hp=        href: https://bloc.tail4810cb.ts.net:2283
    hp=        container: immich_server
    hp=    - Fichiers:
    hp=        href: "https://bloc.tail4810cb.ts.net:8080" # behind Caddy
    hp=        container: filebrowser
    hp=    - Sans conteneur:
    hp=        href: https://example.org
    hp=    - Piège:
    hp=        href: file:///etc/passwd
    hp=        container: immich_redis
    image=sha256:aa\t2026-12-18T14:18:38.634126333Z
    stat=immich_server\t0.21%\t550.1MiB / 14.57GiB
    stat=immich_redis\t0.63%\t6.18MiB / 14.57GiB

    """

    private static func card(_ suite: TestSuite) {
        typealias C = ForkServerCommand
        let found = ForkServerParser.details(from: details)
        let server = found["immich_server"]
        suite.expect(server?.restarts == 1 && server?.ports == [2283] && server?.image == "immich-server:v4",
                     "restarts, TCP ports reachable from elsewhere once each, the image without its registry")
        suite.expect(server?.startedAt == Date(timeIntervalSince1970: 1_797_868_975), "nanoseconds are dropped from a start")
        suite.expect(server?.imageCreated != nil && found["immich_redis"]?.imageCreated == nil, "the image date when Docker gave it")
        suite.expect(server?.cpu.map { abs($0 - 0.0021) < 1e-9 } == true
                        && server?.memory.map { abs($0 - 550.1 * 1_048_576) < 1 } == true, "what it uses")
        suite.expect(found["immich_redis"]?.image == "valkey:9" && found["immich_redis"]?.ports == [], "a pinned digest is dropped")
        suite.expect(found["never"]?.startedAt == nil, "a container never started has no start")
        suite.expect(C.detailsScript(names: ["a"])?.contains("exit 0") == true, "one container gone does not lose the others")
        suite.expect(ForkServerParser.bytes("1.5GB") == 1.5e9 && ForkServerParser.bytes("12kB") == 12_000
                        && ForkServerParser.bytes("abc") == nil, "decimal units too")

        suite.expect(C.detailsScript(names: ["immich_server", "immich_redis"])?.contains("'immich_server' 'immich_redis'") == true,
                     "names go in quoted")
        for bad in ["x; rm -rf /", "-f", "a'b", "", "a b", "$(id)"] {
            suite.expect(C.detailsScript(names: ["ok", bad]) == nil && C.actionScript(.stop, name: bad) == nil,
                         "\(bad) never reaches a script")
        }
        suite.expect(C.actionScript(.restart, name: "immich_server") == "docker restart 'immich_server' >/dev/null\n", "the restart")
        suite.expect(ForkServerAction.stop.asksFirst && ForkServerAction.restart.asksFirst && !ForkServerAction.start.asksFirst,
                     "stopping and restarting ask twice")
        suite.expect(C.hostname(fromConfig: "user bloc\nhostname 192.168.1.68\nport 22\n") == "192.168.1.68", "ssh -G gives the host")
        suite.expect(C.host(of: "bloc@bloc") == "bloc" && C.host(of: "server") == "server", "the host of an address")
        suite.expect(server?.links.map(\.absoluteString) == ["https://bloc.tail4810cb.ts.net:2283"],
                     "the page Homepage gives for a container")
        suite.expect(found["filebrowser"]?.links.map(\.absoluteString) == ["https://files.example", "https://bloc.tail4810cb.ts.net:8080"],
                     "its Homepage label first, then services.yaml, quotes and comment dropped")
        suite.expect(found["immich_redis"]?.links == [], "only web pages, never another scheme")
        suite.expect(C.pageLabel(URL(string: "https://bloc.tail4810cb.ts.net:3000")!) == ":3000"
                        && C.pageLabel(URL(string: "https://bloc.tail4810cb.ts.net")!) == "bloc.tail4810cb.ts.net", "a button says its port or host")
        suite.expect(C.detailsScript(names: ["a"])?.contains("services.yaml") == true, "Homepage's list is read")
        suite.expect(C.webURL(host: "bloc", port: 443)?.absoluteString == "https://bloc", "port 443 is HTTPS")
        suite.expect(C.webURL(host: "bloc", port: 2283)?.absoluteString == "http://bloc:2283"
                        && C.webURL(host: "fe80::1", port: 80)?.absoluteString == "http://[fe80::1]:80"
                        && C.webURL(host: "bloc", port: 0) == nil, "a page per port")
    }

    private static func strings(_ suite: TestSuite) {
        let all = AppLanguage.allCases.map(ForkServerStrings.strings)
        suite.expect(all.allSatisfy { strings in
            Mirror(reflecting: strings).children.allSatisfy {
                guard let value = $0.value as? String else { return false }
                return !value.isEmpty && !value.contains("\u{2014}")
            }
        }, "every server text exists in every language, without an em dash")
        suite.expect(all.allSatisfy { text in
            [text.connected, text.offlineSince, text.upSince, text.runningCount, text.attentionCount, text.runningSince, text.restartCount, text.imageDate].allSatisfy { $0.components(separatedBy: "%@").count == 2 }
        }, "the texts that take a value take one in every language")
        suite.expect(AppLanguage.allCases.allSatisfy { !ForkServerRules.duration(3 * 86_400 + 7_200, locale: $0.formattingLocale()).isEmpty },
                     "an uptime reads in every language")
    }
}
