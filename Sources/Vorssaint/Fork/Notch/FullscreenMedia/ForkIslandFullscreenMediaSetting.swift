// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial

import SwiftUI

/// The island's display card (seam `notch-fullscreen-media5`), under the
/// official "Hide content in full screen": shown only while that one is
/// off, since it already hides everything in full screen.
struct ForkIslandFullscreenMediaSetting: View {
    @AppStorage(ForkDefaultsKey.islandHidesFullscreenMedia) private var hides = true
    @AppStorage(DefaultsKey.notchHideInFullscreen) private var hidesEverything = false
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        if !hidesEverything {
            let text = ForkIslandFullscreenMediaStrings.strings(l10n.language)
            SettingsRow(symbol: "play.rectangle", title: text.title, caption: text.caption) {
                Toggle(text.title, isOn: $hides).labelsHidden().toggleStyle(.switch)
            }
            .onChange(of: hides) { _, _ in ForkIslandFullscreenMedia.shared.settingChanged() }
        }
    }
}
