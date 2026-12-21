// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Nans MATTIA

import SwiftUI

/// Under the switch: which server, and a button to try it.
struct ForkServerSettingsView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var server = ForkServerService.shared
    @AppStorage(ForkDefaultsKey.homeServerEnabled) private var enabled = false
    @AppStorage(ForkDefaultsKey.homeServerAddress) private var address = ""
    @State private var draft = ""

    private var text: ForkServerStrings { ForkServerStrings.strings(l10n.language) }
    private var draftIsValid: Bool { ForkServerAddress.parse(draft) != nil }

    var body: some View {
        Section {
            TextField(text.addressTitle, text: $draft, prompt: Text(text.addressPrompt))
                .textContentType(.username)
                .autocorrectionDisabled()
                .onSubmit(save)
            if !draft.isEmpty, !draftIsValid {
                caption(text.addressInvalid).foregroundStyle(.red)
            } else {
                caption(text.addressHint)
            }
            HStack(spacing: 10) {
                Button(server.isRefreshing ? text.testing : text.test) {
                    save()
                    server.refreshNow()
                }
                .disabled(!enabled || !draftIsValid || server.isRefreshing)
                result
            }
        }
        .onAppear {
            draft = address
            server.viewDidAppear()
        }
        // Changed elsewhere (a restored backup): the field follows, so
        // leaving the page never writes the old address back.
        .onChange(of: address) { _, value in draft = value }
        .onDisappear {
            save()
            server.viewDidDisappear()
        }
    }

    @ViewBuilder
    private var result: some View {
        if server.isRefreshing {
            ProgressView().controlSize(.small)
        } else if let failure = server.failure {
            Label(text.message(failure), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.caption)
        } else if let snapshot = server.snapshot {
            Label(String(format: text.connected, snapshot.hostname), systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.caption)
        }
    }

    /// Kept only when it is an address: a half-typed one changes nothing.
    private func save() {
        if draft.trimmingCharacters(in: .whitespaces).isEmpty, !address.isEmpty {
            address = ""
            server.addressDidChange()
            return
        }
        guard let parsed = ForkServerAddress.parse(draft) else { return }
        draft = parsed
        guard parsed != address else { return }
        address = parsed
        server.addressDidChange()
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
