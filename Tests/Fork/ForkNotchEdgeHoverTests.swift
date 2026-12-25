// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Nans MATTIA

import CoreGraphics
import Foundation

/// The pointer stopped against the camera housing counts as the closed
/// island: which points press against its edges, and when the band applies.
enum ForkNotchEdgeHoverTests {
    private typealias Support = ForkNotchEdgeHoverSupport

    // A 14-inch MacBook Pro: 1512 × 982 points, the housing 185 × 32 at the top.
    private static let island = CGRect(x: 663, y: 950, width: 185, height: 32)

    static func run(_ suite: TestSuite) {
        edges(suite)
        outside(suite)
        applies(suite)
    }

    private static func edges(_ suite: TestSuite) {
        suite.expect(Support.touchesEdge(CGPoint(x: 755, y: 949.5), island: island),
                     "the pointer stopped under the camera presses against it")
        suite.expect(Support.touchesEdge(CGPoint(x: 663, y: 947), island: island),
                     "under the left corner, within the band")
        suite.expect(Support.touchesEdge(CGPoint(x: 848, y: 949), island: island),
                     "under the right corner")
        suite.expect(Support.touchesEdge(CGPoint(x: 662, y: 970), island: island),
                     "stopped against the left side, coming along the menu bar")
        suite.expect(Support.touchesEdge(CGPoint(x: 850, y: 975), island: island),
                     "stopped against the right side")
    }

    private static func outside(_ suite: TestSuite) {
        suite.expect(!Support.touchesEdge(CGPoint(x: 755, y: 960), island: island),
                     "inside the island is the island's own business")
        suite.expect(!Support.touchesEdge(CGPoint(x: 755, y: 946), island: island),
                     "a menu or a title bar a few points under the camera is left alone")
        suite.expect(!Support.touchesEdge(CGPoint(x: 600, y: 949), island: island),
                     "under the menu bar beside the camera")
        suite.expect(!Support.touchesEdge(CGPoint(x: 655, y: 970), island: island),
                     "a menu bar icon beside the camera")
        suite.expect(!Support.touchesEdge(CGPoint(x: 660, y: 948), island: island),
                     "diagonally off the corner")
        suite.expect(!Support.touchesEdge(CGPoint(x: 755, y: 949), island: .zero),
                     "no island, no band")
        suite.expect(!Support.touchesEdge(CGPoint(x: 755, y: 949), island: island, band: 0),
                     "an empty band catches nothing")
    }

    private static func applies(_ suite: TestSuite) {
        suite.expect(Support.applies(enabled: true, running: true, floats: false, expanded: false, peeking: false),
                     "a closed island over a camera")
        suite.expect(!Support.applies(enabled: false, running: true, floats: false, expanded: false, peeking: false),
                     "the island switched off")
        suite.expect(!Support.applies(enabled: true, running: false, floats: false, expanded: false, peeking: false),
                     "the island not running (locked, asleep)")
        suite.expect(!Support.applies(enabled: true, running: true, floats: true, expanded: false, peeking: false),
                     "a floating capsule, which the pointer can enter")
        suite.expect(!Support.applies(enabled: true, running: true, floats: false, expanded: true, peeking: false),
                     "an open island")
        suite.expect(!Support.applies(enabled: true, running: true, floats: false, expanded: false, peeking: true),
                     "a peeking island")
    }
}
