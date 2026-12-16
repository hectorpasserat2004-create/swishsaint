// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial

import CoreGraphics
import Foundation

/// The closed island and a video in full screen: which app counts as the
/// one playing, which windows count as full screen, and the texts.
enum ForkIslandFullscreenMediaTests {
    private typealias Support = ForkIslandFullscreenMediaSupport
    private typealias Window = ForkIslandFullscreenMediaSupport.Window

    static func run(_ suite: TestSuite) {
        player(suite)
        fullscreen(suite)
        decision(suite)
        texts(suite)
    }

    private static func player(_ suite: TestSuite) {
        suite.expect(Support.isPlayer(frontPID: 42, frontBundle: "com.google.Chrome", playerPID: 42, playerBundle: nil),
                     "the app in front playing, by its process")
        suite.expect(Support.isPlayer(frontPID: 42, frontBundle: "com.google.Chrome", playerPID: 7,
                                      playerBundle: "com.google.Chrome"),
                     "the app in front playing, by its name")
        suite.expect(Support.isPlayer(frontPID: 42, frontBundle: "com.google.Chrome", playerPID: 7,
                                      playerBundle: "com.google.Chrome.helper"),
                     "a browser's helper plays for the browser")
        suite.expect(Support.isPlayer(frontPID: 42, frontBundle: "com.apple.Safari", playerPID: 7,
                                      playerBundle: "com.apple.WebKit.GPU"),
                     "a web page in Safari plays through WebKit")
        suite.expect(!Support.isPlayer(frontPID: 42, frontBundle: "com.google.Chrome", playerPID: 7,
                                       playerBundle: "com.spotify.client"),
                     "music from another app is not the video in front")
        suite.expect(!Support.isPlayer(frontPID: nil, frontBundle: nil, playerPID: 7, playerBundle: "com.apple.TV"),
                     "no app in front, nothing hidden")
        suite.expect(!Support.isPlayer(frontPID: 42, frontBundle: "com.google", playerPID: 7,
                                       playerBundle: "com.googlechrome"),
                     "a name that only starts the same is another app")
    }

    private static let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private static let external = CGRect(x: 1512, y: 0, width: 2560, height: 1440)

    private static func window(_ bounds: CGRect, pid: pid_t = 42, layer: Int = 0, alpha: Double = 1) -> Window {
        Window(ownerPID: pid, layer: layer, alpha: alpha, bounds: bounds)
    }

    private static func fullscreen(_ suite: TestSuite) {
        let displays = [laptop, external]
        // A full-screen Space on a Mac with a notch: the picture stops under the camera's band.
        let underNotch = CGRect(x: 0, y: 38, width: 1512, height: 944)
        suite.expect(Support.showsFullscreen(frontPID: 42, windows: [window(underNotch)], displays: displays,
                                             fullscreenSpace: true),
                     "a window filling a full-screen Space under the notch is in full screen")
        suite.expect(Support.showsFullscreen(frontPID: 42, windows: [window(external)], displays: displays,
                                             fullscreenSpace: true),
                     "on the external display too")
        // Zoomed, under the menu bar, Dock hidden: not full screen.
        let zoomed = CGRect(x: 0, y: 38, width: 1512, height: 944)
        suite.expect(!Support.showsFullscreen(frontPID: 42, windows: [window(zoomed)], displays: displays,
                                              fullscreenSpace: false),
                     "a zoomed window on the desktop is not full screen")
        suite.expect(Support.showsFullscreen(frontPID: 42, windows: [window(laptop, layer: 3)], displays: displays,
                                             fullscreenSpace: false),
                     "a player's own full screen covers the whole display")
        suite.expect(!Support.showsFullscreen(frontPID: 42, windows: [window(laptop, pid: 9)], displays: displays,
                                              fullscreenSpace: true),
                     "another app's window does not count")
        suite.expect(!Support.showsFullscreen(frontPID: 42, windows: [window(laptop, alpha: 0)], displays: displays,
                                              fullscreenSpace: true),
                     "an invisible window does not count")
        let half = CGRect(x: 0, y: 38, width: 756, height: 944)
        suite.expect(!Support.showsFullscreen(frontPID: 42, windows: [window(half)], displays: displays,
                                              fullscreenSpace: true),
                     "a split-view half is not the video filling the screen")
        suite.expect(!Support.showsFullscreen(frontPID: 42, windows: [], displays: [], fullscreenSpace: true),
                     "no display, nothing in full screen")
    }

    private static func decision(_ suite: TestSuite) {
        var asked = false
        suite.expect(!Support.hides(enabled: false, isPlayer: true, showsFullscreen: { asked = true; return true })
                        && !asked,
                     "off: never hidden, and the windows are not even read")
        suite.expect(!Support.hides(enabled: true, isPlayer: false, showsFullscreen: { asked = true; return true })
                        && !asked,
                     "music from another app: shown, windows not read")
        suite.expect(Support.hides(enabled: true, isPlayer: true, showsFullscreen: { true }),
                     "the video playing in full screen: hidden")
        suite.expect(!Support.hides(enabled: true, isPlayer: true, showsFullscreen: { false }),
                     "the same video in a window: shown")
    }

    private static func texts(_ suite: TestSuite) {
        for language in AppLanguage.forkTranslated {
            let text = ForkIslandFullscreenMediaStrings.strings(language)
            suite.expect(!text.title.isEmpty && !text.caption.isEmpty && text.title.count <= 70,
                         "\(language.rawValue): the setting is written, its title short")
        }
        suite.expect(ForkIslandFullscreenMediaStrings.strings(.fr).title
                        == "Masquer la lecture pendant une vidéo en plein écran", "the French title")
    }
}
