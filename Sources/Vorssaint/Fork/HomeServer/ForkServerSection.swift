// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Nans MATTIA

import AppKit
import SwiftUI

/// The island's « Server » section (⌥⌘J, seams `notch-server*`): whether the
/// home server answers, its processor, memory and disk, and its containers,
/// what needs a look first. Refresh beside the camera.
struct ForkServerSection: View {
    @ObservedObject var service: NotchService
    let size: CGSize
    @ObservedObject private var server = ForkServerService.shared
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.notchSettingsPreview) private var preview

    private var text: ForkServerStrings { ForkServerStrings.strings(l10n.language) }
    private var locale: Locale { l10n.language.formattingLocale() }

    /// At launch: the island's own code reaches the section through these
    /// hooks, never by its name.
    static func start() {
        NotchModule.homeServerHooks = (
            title: { ForkServerStrings.strings($0).cardTitle },
            summary: { ForkServerStrings.strings(L10n.shared.language).islandSummary },
            isAvailable: { $0.bool(forKey: ForkDefaultsKey.homeServerEnabled) })
    }

    var body: some View {
        content
            .frame(width: size.width, height: size.height, alignment: .top)
            .notchBand(leading: { EmptyView() }, trailing: {
                if preview || server.address != nil {
                    NotchIconButton(symbol: "arrow.clockwise", title: text.refresh) {
                        if !preview { server.refreshNow() }
                    }
                    .opacity(server.isRefreshing ? 0.4 : 1)
                }
            })
            .onAppear { if !preview { server.viewDidAppear() } }
            .onDisappear { if !preview { server.viewDidDisappear() } }
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = preview ? Self.sample : server.snapshot {
            ScrollView {
                VStack(spacing: NotchLayout.clipboardCardSpacing) {
                    header(snapshot, stale: !preview && server.failure != nil)
                    gauges(snapshot)
                    containers(snapshot)
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.automatic)
            .notchScrollEdgeFade()
        } else if server.address == nil {
            NotchEmptyView(symbol: "server.rack", message: text.notConfigured) {
                NotchPillButton(title: text.openSettings, prominent: true) {
                    service.perform { ForkSettingsPages.open(.homeServer) }
                }
            }
        } else if let failure = server.failure {
            NotchEmptyView(symbol: "exclamationmark.triangle", message: text.message(failure))
        } else {
            NotchEmptyView(symbol: "server.rack", message: text.loading)
        }
    }

    // MARK: The server

    private func header(_ snapshot: ForkServerSnapshot, stale: Bool) -> some View {
        let status: String = {
            guard stale, let date = server.lastUpdated else {
                return String(format: text.upSince, ForkServerRules.duration(snapshot.uptime, locale: locale))
            }
            return String(format: text.offlineSince,
                          date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)))
        }()
        return HStack(spacing: 8) {
            Circle()
                .fill(stale ? Color.orange : Color.green)
                .frame(width: 7, height: 7)
            Text(snapshot.hostname)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: 6)
            Text(status)
                .font(.system(size: 10.5))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(snapshot.hostname)
        .accessibilityValue(status)
    }

    private func gauges(_ snapshot: ForkServerSnapshot) -> some View {
        HStack(spacing: NotchLayout.clipboardCardSpacing) {
            gauge(text.cpu, snapshot.cpu)
            gauge(text.memory, snapshot.memory?.fraction)
            gauge(text.disk, snapshot.disk?.fraction)
        }
    }

    private func gauge(_ title: String, _ fraction: Double?) -> some View {
        let value = fraction.map { ForkServerRules.percent($0, locale: locale) } ?? "–"
        let tint = Self.tint(fraction)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(value)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            GeometryReader { area in
                Capsule(style: .continuous)
                    .fill(.white.opacity(0.12))
                    .overlay(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(tint)
                            .frame(width: max(4, area.size.width * (fraction ?? 0)))
                    }
            }
            .frame(height: 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .modifier(NotchControlSurface(cornerRadius: 14, interactive: false))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }

    private static func tint(_ fraction: Double?) -> Color {
        guard let fraction else { return .white.opacity(0.4) }
        return fraction >= 0.9 ? .red : fraction >= 0.75 ? .orange : .green
    }

    @ViewBuilder
    private func containers(_ snapshot: ForkServerSnapshot) -> some View {
        switch snapshot.docker {
        case .missing: note(text.dockerMissing)
        case .denied: note(text.dockerDenied)
        case .listed(let list) where list.isEmpty: note(text.noContainers)
        case .listed(let list):
            VStack(spacing: 0) {
                ForEach(list) { row($0) }
            }
            .padding(.vertical, 4)
            .modifier(NotchControlSurface(cornerRadius: 14, interactive: false))
        }
    }

    private func row(_ container: ForkServerSnapshot.Container) -> some View {
        let state = text.state(container)
        let tint: Color = container.needsAttention ? (container.state == .restarting ? .orange : .red)
            : container.health == .starting ? .orange : .green
        return HStack(spacing: 8) {
            Circle()
                .fill(tint)
                .frame(width: 6, height: 6)
            Text(container.name)
                .font(.system(size: 12))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 6)
            Text(state)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(container.needsAttention ? tint : Color.white.opacity(0.6))
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(height: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(container.name)
        .accessibilityValue(state)
    }

    private func note(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    /// The Settings preview asks the server nothing.
    private static let sample = ForkServerSnapshot(
        hostname: "server", uptime: 3 * 86_400 + 4 * 3_600, cpu: 0.12,
        memory: .init(used: 3.2e9, total: 15e9), disk: .init(used: 43e9, total: 914e9),
        docker: .listed([
            .init(name: "immich_server", state: .running, health: .healthy),
            .init(name: "open-webui", state: .running, health: .healthy),
            .init(name: "ollama", state: .running, health: nil),
        ]))
}

/// The section's options in the island's Content tab (seam `notch-server7`):
/// which server, set on the feature's page, never a copy.
struct ForkServerIslandSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(ForkDefaultsKey.homeServerAddress) private var address = ""

    var body: some View {
        let text = ForkServerStrings.strings(l10n.language)
        HStack(spacing: 8) {
            Label(address.isEmpty ? text.notConfigured : address, systemImage: "server.rack")
                .lineLimit(1)
            Spacer()
            Button(text.openFeatureSettings) { ForkSettingsPages.open(.homeServer) }
        }
        .controlSize(.small)
    }
}
