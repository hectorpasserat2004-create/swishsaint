// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Nans MATTIA

import AppKit
import SwiftUI

/// One app of the home server, opened from its tile: each container, since
/// when it runs and how often it restarted on its own, what it uses, its
/// image, the pages it serves, and Restart / Stop / Start. Stopping and
/// restarting ask twice.
struct ForkServerAppCard: View {
    let app: ForkServerSnapshot.App
    @ObservedObject var service: NotchService
    @ObservedObject private var server = ForkServerService.shared
    @ObservedObject private var l10n = L10n.shared
    /// The button waiting for its second click.
    @State private var confirming: (name: String, action: ForkServerAction)?

    private var text: ForkServerStrings { ForkServerStrings.strings(l10n.language) }
    private var locale: Locale { l10n.language.formattingLocale() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NotchLayout.clipboardCardSpacing) {
                header
                ForEach(app.containers) { container($0) }
                if server.details.isEmpty {
                    note(server.detailsFailure.map(text.message) ?? text.detailsLoading)
                }
            }
            .padding(.bottom, 4)
        }
        .scrollIndicators(.automatic)
        .notchScrollEdgeFade()
    }

    private var ports: [Int] {
        Array(Set(app.containers.flatMap { server.details[$0.name]?.ports ?? [] })).sorted()
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(app.name)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 6)
            ForEach(ports.prefix(3), id: \.self) { port in
                Button { open(port) } label: {
                    Label(":\(port)", systemImage: "safari")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .modifier(NotchControlSurface(cornerRadius: 11))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(text.openWeb)
                .accessibilityLabel(text.openWeb)
                .accessibilityValue(":\(port)")
            }
        }
        .padding(.horizontal, 4)
    }

    private func open(_ port: Int) {
        guard let host = server.webHost ?? server.address.map(ForkServerCommand.host(of:)),
              let url = ForkServerCommand.webURL(host: host, port: port) else { return }
        service.perform { NSWorkspace.shared.open(url) }
    }

    // MARK: A container

    private func container(_ container: ForkServerSnapshot.Container) -> some View {
        let detail = server.details[container.name]
        let tint: Color = container.needsAttention ? (container.state == .restarting ? .orange : .red) : .green
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 6, height: 6)
                Text(container.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 6)
                Text(text.state(container))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(container.needsAttention ? tint : Color.white.opacity(0.6))
            }
            if let detail {
                ForEach(lines(container, detail), id: \.self) { line in
                    Text(line)
                        .font(.system(size: 10.5))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            buttons(container)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(NotchControlSurface(cornerRadius: 14, interactive: false))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(container.name)
    }

    /// Since when · restarts, then what it uses, then its image.
    private func lines(_ container: ForkServerSnapshot.Container, _ detail: ForkServerDetail) -> [String] {
        var result: [String] = []
        var first: [String] = []
        if container.state == .running, let started = detail.startedAt {
            first.append(String(format: text.runningSince,
                                ForkServerRules.duration(Date().timeIntervalSince(started), locale: locale)))
        }
        if detail.restarts > 0 { first.append(String(format: text.restartCount, "\(detail.restarts)")) }
        if !first.isEmpty { result.append(first.joined(separator: " · ")) }
        var use: [String] = []
        if let cpu = detail.cpu { use.append("\(text.cpu) \(ForkServerRules.percent(cpu, locale: locale))") }
        if let memory = detail.memory {
            use.append("\(text.memory) \(ByteCountFormatter.string(fromByteCount: Int64(memory), countStyle: .memory))")
        }
        if container.state == .running, !use.isEmpty { result.append(use.joined(separator: " · ")) }
        var image = detail.image
        if let date = detail.imageCreated {
            image += " · " + String(format: text.imageDate,
                                    date.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: locale)))
        }
        result.append(image)
        return result
    }

    @ViewBuilder
    private func buttons(_ container: ForkServerSnapshot.Container) -> some View {
        if server.acting == container.name {
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text(text.working).font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            .frame(height: 24)
        } else {
            HStack(spacing: 6) {
                if container.state == .running || container.state == .restarting || container.state == .paused {
                    button(.restart, container)
                    button(.stop, container)
                } else {
                    button(.start, container)
                }
                if server.actionFailed == container.name {
                    Text(text.actionFailed)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.red)
                        .lineLimit(1)
                }
            }
            .disabled(server.acting != nil || !ForkServerCommand.isSafeName(container.name))
        }
    }

    private func button(_ action: ForkServerAction, _ container: ForkServerSnapshot.Container) -> some View {
        let waiting = confirming?.name == container.name && confirming?.action == action
        let title = waiting ? text.confirm : label(action)
        return NotchPillButton(title: title, prominent: waiting) {
            if action.asksFirst, !waiting {
                confirming = (container.name, action)
                // A second click within a few seconds, or nothing happens.
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                    if confirming?.name == container.name && confirming?.action == action { confirming = nil }
                }
                return
            }
            confirming = nil
            server.perform(action, on: container.name)
        }
        .accessibilityLabel("\(label(action)) \(container.name)")
    }

    private func label(_ action: ForkServerAction) -> String {
        switch action {
        case .restart: return text.restartAction
        case .stop: return text.stopAction
        case .start: return text.startAction
        }
    }

    private func note(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}
