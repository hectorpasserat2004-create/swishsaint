// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Nans MATTIA

import AppKit

/// Opens the closed island when the pointer presses against the camera
/// housing it hugs (`ForkNotchEdgeHoverSupport`). macOS can stop the pointer
/// at the housing's edge, so the island's own tracking area never hears it.
///
/// Two halves: the hook `NotchGeometry.edgeTouch` (seam `notch-edge-hover`)
/// makes every hover check of the island count the band as the island, and a
/// mouse-move monitor tells the island when the pointer reaches or leaves the
/// band, as its tracking area would. The island's own rules then decide:
/// hover opening, its delay, full screen, a pinned or busy island.
///
/// The monitor exists only while the island is on. Main thread only.
final class ForkNotchEdgeHover {
    static let shared = ForkNotchEdgeHover()

    private var monitors: [Any] = []
    private var defaultsObserver: NSObjectProtocol?
    private var touching = false

    private init() {}

    /// At launch (`ForkBootstrap`).
    static func start() {
        NotchGeometry.edgeTouch = { point, island in
            shared.applies && ForkNotchEdgeHoverSupport.touchesEdge(point, island: island)
        }
        shared.defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            shared.sync()
        }
        shared.sync()
    }

    private var applies: Bool {
        let island = NotchService.shared
        return ForkNotchEdgeHoverSupport.applies(enabled: !monitors.isEmpty, running: island.running,
                                                 floats: island.geometry.floats,
                                                 expanded: island.expanded, peeking: island.peeking)
    }

    /// Follows the pointer only while the island is on, and lets go of it
    /// the moment the island is switched off.
    private func sync() {
        let wanted = NotchSupport.isEnabled()
        guard wanted != !monitors.isEmpty else { return }
        if wanted {
            if let token = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
                self?.pointerMoved()
            }) { monitors.append(token) }
            if let token = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
                self?.pointerMoved()
                return event
            }) { monitors.append(token) }
        } else {
            monitors.forEach(NSEvent.removeMonitor)
            monitors = []
            touching = false
        }
    }

    private func pointerMoved() {
        guard applies else { touching = false; return }
        let island = NotchService.shared
        let frame = island.geometry.frame(for: island.geometry.collapsed)
        let now = ForkNotchEdgeHoverSupport.touchesEdge(NSEvent.mouseLocation, island: frame)
        guard now != touching else { return }
        touching = now
        // Told as the island's tracking area would tell it: the island reads
        // the pointer again and applies its own rules.
        island.hover(now)
    }
}
