// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Nans MATTIA

import CoreGraphics

/// The closed island over a camera housing has exactly the housing's size
/// when nothing shows beside it, and macOS can keep the pointer out of the
/// housing altogether: the pointer then stops against its lower edge, or
/// against a side when it slides along the menu bar, and never enters the
/// island. A thin band along those edges counts as the island, so that
/// pressing against the camera opens it as entering it would.
enum ForkNotchEdgeHoverSupport {
    /// Wide enough for a pointer stopped a point or two short of the edge,
    /// narrow enough not to catch a menu or a title bar aimed at below it.
    static let band: CGFloat = 3

    /// Whether `point` presses against the lower edge or a side of `island`,
    /// in screen coordinates (origin at the bottom left, as AppKit gives them).
    /// The island itself is not part of the band: it hears its own pointer.
    static func touchesEdge(_ point: CGPoint, island: CGRect, band: CGFloat = band) -> Bool {
        guard !island.isEmpty, band > 0 else { return false }
        let below = point.x >= island.minX && point.x <= island.maxX
            && point.y < island.minY && point.y >= island.minY - band
        let beside = point.y >= island.minY && point.y <= island.maxY
            && ((point.x < island.minX && point.x >= island.minX - band)
                || (point.x > island.maxX && point.x <= island.maxX + band))
        return below || beside
    }

    /// Whether the band applies at all: only a closed island that hugs a
    /// camera housing. A floating capsule, an open island or a peek leave the
    /// pointer free to enter them.
    static func applies(enabled: Bool, running: Bool, floats: Bool, expanded: Bool, peeking: Bool) -> Bool {
        enabled && running && !floats && !expanded && !peeking
    }
}
