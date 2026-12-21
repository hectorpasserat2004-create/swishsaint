// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Nans MATTIA

import AppKit
import SwiftUI

extension View {
    /// The island's System page with its Server tab (seam `notch-server-tab`).
    /// Without the feature, the page is untouched. A tab, not a page of its
    /// own: the island holds twenty pages at most (official NotchTests).
    func forkServerTab(service: NotchService, size: CGSize) -> some View {
        modifier(ForkServerSystemTabs(service: service, size: size))
    }
}

/// Which side of the System page shows: this Mac or the home server. Kept
/// for the session only, like the clipboard's Dictations tab.
final class ForkServerTabState: ObservableObject {
    enum Tab { case mac, server }
    static let shared = ForkServerTabState()
    @Published var tab = Tab.mac {
        didSet { if tab == .mac { closeApp() } }
    }
    /// The app whose card is open, in the Server tab.
    @Published private(set) var openApp: String?
    private init() {}

    func open(_ app: ForkServerSnapshot.App) {
        openApp = app.name
        ForkServerService.shared.openDetails(of: app)
    }

    func closeApp() {
        guard openApp != nil else { return }
        openApp = nil
        ForkServerService.shared.closeDetails()
    }
}

/// The System page, or the server in its place, with the two tabs at the
/// start of the island's top row.
private struct ForkServerSystemTabs: ViewModifier {
    @ObservedObject var service: NotchService
    let size: CGSize
    @ObservedObject private var state = ForkServerTabState.shared
    @AppStorage(ForkDefaultsKey.homeServerEnabled) private var enabled = false
    @Environment(\.notchSettingsPreview) private var preview

    func body(content: Content) -> some View {
        if !enabled || preview {
            content
        } else if state.tab == .server {
            ForkServerPage(service: service, size: size)
        } else {
            content.transformPreference(NotchBandKey.self) { items in
                items.leading = AnyView(ForkServerTabs(page: items.leading))
            }
        }
    }
}

/// Mac and Server as two of the island's glyph buttons, the chosen one
/// filled, then the page's own control. Where a side beside the camera has
/// no room for both, one button switches between the two.
struct ForkServerTabs: View {
    let page: AnyView?
    @ObservedObject private var state = ForkServerTabState.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let server = ForkServerStrings.strings(l10n.language).cardTitle
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                NotchIconButton(symbol: NotchModule.system.symbol, title: NotchModule.system.title(l10n.language),
                                selected: state.tab == .mac) {
                    state.tab = .mac
                }
                NotchIconButton(symbol: "server.rack", title: server, selected: state.tab == .server) {
                    state.tab = .server
                }
                if let page { page }
            }
            HStack(spacing: 6) {
                NotchIconButton(symbol: "server.rack", title: server, selected: state.tab == .server) {
                    state.tab = state.tab == .server ? .mac : .server
                }
                if let page { page }
            }
        }
    }
}

/// The Server tab: whether the home server answers, its processor, memory
/// and disk, and its containers, what needs a look first. Refresh beside
/// the camera.
struct ForkServerPage: View {
    @ObservedObject var service: NotchService
    let size: CGSize
    @ObservedObject private var server = ForkServerService.shared
    @ObservedObject private var l10n = L10n.shared

    private var text: ForkServerStrings { ForkServerStrings.strings(l10n.language) }
    private var locale: Locale { l10n.language.formattingLocale() }

    @ObservedObject private var state = ForkServerTabState.shared

    var body: some View {
        content
            .frame(width: size.width, height: size.height, alignment: .top)
            .notchBand(leading: {
                if state.openApp != nil {
                    NotchIconButton(symbol: "chevron.left", title: text.back) { state.closeApp() }
                } else {
                    ForkServerTabs(page: nil)
                }
            }, trailing: {
                if server.address != nil {
                    NotchIconButton(symbol: "arrow.clockwise", title: text.refresh) { server.refreshNow() }
                        .opacity(server.isRefreshing ? 0.4 : 1)
                }
            })
            .onAppear {
                server.viewDidAppear()
                if state.openApp != nil { service.setPageLayer(.system) { state.closeApp() } }
            }
            .onDisappear {
                server.viewDidDisappear()
                state.closeApp()
                service.setPageLayer(.system, close: nil)
            }
            // Escape leaves the card first, then the island.
            .onChange(of: state.openApp) { _, app in
                service.setPageLayer(.system, close: app == nil ? nil : { state.closeApp() })
            }
    }

    @ViewBuilder
    private var content: some View {
        if let name = state.openApp, let app = server.snapshot?.apps.first(where: { $0.name == name }) {
            ForkServerAppCard(app: app, service: service)
        } else if let snapshot = server.snapshot {
            ScrollView {
                VStack(spacing: NotchLayout.clipboardCardSpacing) {
                    header(snapshot, stale: server.failure != nil)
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
            // A refused key or a changed identity is not a server that is off.
            if let failure = server.failure, failure != .unreachable { return text.message(failure) }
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
        case .listed:
            VStack(alignment: .leading, spacing: 6) {
                summary(snapshot)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 6)], spacing: 6) {
                    ForEach(snapshot.apps) { tile($0) }
                }
            }
        }
    }

    /// « Containers · 9/9 running », or how many need a look.
    private func summary(_ snapshot: ForkServerSnapshot) -> some View {
        let trouble = snapshot.apps.filter { $0.trouble != nil }.count
        let value = trouble == 0 ? String(format: text.runningCount, snapshot.runningSummary)
            : String(format: text.attentionCount, "\(trouble)")
        return HStack(spacing: 6) {
            Text(text.containers)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Image(systemName: trouble == 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 10.5))
                .foregroundStyle(trouble == 0 ? Color.green : Color.orange)
            Text(value)
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(trouble == 0 ? Color.white.opacity(0.75) : Color.orange)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.containers)
        .accessibilityValue(value)
    }

    /// One app: its light, its name, how many of its parts run; what is
    /// wrong when something is.
    private func tile(_ app: ForkServerSnapshot.App) -> some View {
        let tint: Color = app.trouble.map { $0.state == .restarting ? .orange : .red }
            ?? (app.containers.contains { $0.health == .starting } ? .orange : .green)
        let count = "\(app.running)/\(app.containers.count)"
        let detail = app.trouble.map { trouble in
            app.containers.count > 1 ? "\(trouble.name): \(text.state(trouble))" : text.state(trouble)
        }
        return Button { state.open(app) } label: { VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                Text(app.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if app.containers.count > 1 {
                    Text(count)
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(app.trouble == nil ? Color.white.opacity(0.5) : tint)
                }
            }
            if let detail {
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(NotchControlSurface(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
        .help(app.containers.map { "\($0.name): \(text.state($0))" }.joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.name)
        .accessibilityValue(detail ?? String(format: text.runningCount, count))
    }

    private func note(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}
