// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial

import AppKit
import Combine

/// Keeps the closed island quiet about a video watched in full screen
/// (`ForkIslandFullscreenMediaSupport`): no sound activity, no cover beside
/// the camera, no song notice. The official island asks through the hook
/// `NotchCompactActivity.fullscreenMediaHides` (seams `notch-fullscreen-media*`),
/// which reads the answer kept here: it is asked at every frame.
///
/// Followed only while something plays and the setting is on: the app in
/// front, the Space in front, and a light poll once a second for a player's
/// own full screen, which announces nothing.
final class ForkIslandFullscreenMedia {
    static let shared = ForkIslandFullscreenMedia()

    /// The last answer, read by the island. Main thread only.
    private(set) var hides = false

    private var subscriptions: Set<AnyCancellable> = []
    private var observers: [NSObjectProtocol] = []
    private var poll: Timer?
    private var settleWork: DispatchWorkItem?

    private init() {}

    /// At launch (`ForkBootstrap`).
    static func start() {
        NotchCompactActivity.fullscreenMediaHides = { shared.hides }
        shared.follow()
    }

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: ForkDefaultsKey.islandHidesFullscreenMedia)
    }

    /// The setting changed: followed or let go at once.
    func settingChanged() {
        syncPolling()
        update()
    }

    private func follow() {
        NotchMusicService.shared.$playback
            .map { [$0 == nil ? "" : "playing", String($0?.track.appPID ?? 0), $0?.track.appBundleIdentifier ?? ""] }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.syncPolling()
                self?.update()
            }
            .store(in: &subscriptions)
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.update()
                // A Space slides in for a moment: its windows are read
                // again once they are in place.
                self?.updateOnceSettled()
            })
        }
    }

    /// The poll runs only while something plays and the setting is on.
    private func syncPolling() {
        let wanted = Self.isEnabled && NotchMusicService.shared.playback != nil
        if wanted, poll == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
            timer.tolerance = 0.3
            RunLoop.main.add(timer, forMode: .common)
            poll = timer
        } else if !wanted {
            poll?.invalidate()
            poll = nil
        }
    }

    private func updateOnceSettled() {
        settleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.update() }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func update() {
        let now = Self.read()
        guard now != hides else { return }
        hides = now
        // As the island does when playback starts or stops. An island that
        // is off or not up yet reads the answer when it comes.
        let island = NotchService.shared
        guard island.presentationWindow != nil else { return }
        island.objectWillChange.send()
        island.refreshPresentation()
    }

    /// Reads the app in front, what plays and the windows on screen. The
    /// window list is read only when the app in front is the one playing.
    private static func read() -> Bool {
        let playback = NotchMusicService.shared.playback
        let front = NSWorkspace.shared.frontmostApplication
        let isPlayer = playback != nil && ForkIslandFullscreenMediaSupport.isPlayer(
            frontPID: front?.processIdentifier, frontBundle: front?.bundleIdentifier,
            playerPID: playback?.track.appPID, playerBundle: playback?.track.appBundleIdentifier)
        return ForkIslandFullscreenMediaSupport.hides(enabled: isEnabled, isPlayer: isPlayer) {
            guard let pid = front?.processIdentifier else { return false }
            let space = SpaceWindowBridge.topology().map { topology in
                topology.displays.contains { display in
                    display.currentSpace.map { display.fullscreenSpaces.contains($0) } == true
                }
            } ?? false
            return ForkIslandFullscreenMediaSupport.showsFullscreen(
                frontPID: pid, windows: windows(), displays: displays(), fullscreenSpace: space)
        }
    }

    private static func windows() -> [ForkIslandFullscreenMediaSupport.Window] {
        guard let entries = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
            let alpha = (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
            return ForkIslandFullscreenMediaSupport.Window(ownerPID: pid, layer: layer, alpha: alpha, bounds: rect)
        }
    }

    /// Display frames in the window list's coordinates (top left origin).
    private static func displays() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { CGDisplayBounds($0) }
    }
}
