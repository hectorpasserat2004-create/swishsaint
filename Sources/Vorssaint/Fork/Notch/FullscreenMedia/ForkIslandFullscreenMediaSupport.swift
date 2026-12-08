// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial

import CoreGraphics
import Foundation

/// When the closed island leaves out what is playing: the video fills the
/// screen in the app that plays it (YouTube or Netflix in a browser, the TV
/// app, a video player), so its sound, cover and song notice would only sit
/// on top of the picture. Music from another app, and every other activity
/// (timer, meeting, dictation), stays.
///
/// Pure: reads nothing itself, so every case is tested in a millisecond.
enum ForkIslandFullscreenMediaSupport {
    /// A window on screen, as the window list gives it.
    struct Window: Equatable {
        let ownerPID: pid_t
        let layer: Int
        let alpha: Double
        let bounds: CGRect
    }

    /// Of the display's area, what a window in a full-screen Space fills at
    /// least: on a Mac with a notch the picture stops under the camera's band.
    static let spaceFill: CGFloat = 0.85

    /// Whether the app in front is the one playing. A web page plays in the
    /// browser, which reports itself, a helper of its own (`<browser>.helper`)
    /// or a WebKit process: those three count for the app in front.
    static func isPlayer(frontPID: pid_t?, frontBundle: String?, playerPID: Int32?, playerBundle: String?) -> Bool {
        if let frontPID, let playerPID, frontPID == playerPID { return true }
        guard let front = frontBundle?.lowercased(), !front.isEmpty,
              let player = playerBundle?.lowercased(), !player.isEmpty else { return false }
        return player == front || player.hasPrefix(front + ".") || player.hasPrefix("com.apple.webkit.")
    }

    /// Whether the app in front shows a window in full screen on one of
    /// `displays`: a window covering a whole display (an app's own full
    /// screen, as a video player's), or, while a full-screen Space is in
    /// front, one filling most of a display (macOS keeps the camera's band
    /// above it on a Mac with a notch).
    static func showsFullscreen(frontPID: pid_t, windows: [Window], displays: [CGRect],
                                fullscreenSpace: Bool) -> Bool {
        let own = windows.filter { $0.ownerPID == frontPID && $0.alpha > 0 && $0.layer >= 0 }
        return displays.contains { display in
            guard !display.isEmpty else { return false }
            return own.contains { window in
                if window.bounds.insetBy(dx: -1, dy: -1).contains(display) { return true }
                guard fullscreenSpace, window.layer == 0 else { return false }
                let shared = window.bounds.intersection(display)
                guard !shared.isNull else { return false }
                // As wide as the display, and most of its height.
                return shared.width >= display.width - 1
                    && shared.width * shared.height >= display.width * display.height * spaceFill
            }
        }
    }

    /// The whole decision: on, something playing in the app in front, and
    /// that app in full screen.
    static func hides(enabled: Bool, isPlayer: Bool, showsFullscreen: () -> Bool) -> Bool {
        enabled && isPlayer && showsFullscreen()
    }
}
