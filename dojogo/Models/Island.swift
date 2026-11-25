// Island.swift
// DojoGo - Islands on the world map and the hotaru economy
//
// World layout, in units of the screen size (the home island's map fills 0…1 × 0…1):
//   home island — the original map (MapVer0), kept exactly as it was
//   new island  — directly north, across a strip of sea (lit route)
// Positions inside an island use the same screen-normalized coordinates as
// Stage.mapPosition, relative to that island's own map.

import Foundation
import CoreGraphics

enum Island: Int, Codable {
    case home = 1
    case north = 2
}

enum WorldLayout {
    /// The new island's map sits this many screen heights above the home map.
    static let northIslandOffsetY: CGFloat = -1.25

    /// Where the voyage boat waits, in each island's own coordinates.
    static let homeBoat = CGPoint(x: 0.13, y: 0.22)
    // North island positions are tuned to the Tsuba island art (art/tsubashimaSprite.png):
    // map pixel (u, v) on its 64×96 grid → x = (u·9.10 − 90.3) / 402, y = v / 96
    // (art shown at screen height on a 402×874 pt screen; columns ~0–9 and ~55–63 are off screen).
    static let northBoat = CGPoint(x: 0.704, y: 0.771)     // moored beside the dock rocks (u 41, v 74)
    /// Off the south port, where the long voyage leg ends before gliding in to the dock.
    static let northOffshore = CGPoint(x: 0.681, y: 0.844)   // u 40, v 81
    /// Where the lit sea route north ends (north island coordinates); the island
    /// past it stays dark until a shimenawa is hung at the dock.
    static let northMistY: CGFloat = 0.80                  // v 77, just below the moored boat
    /// Where the avatar stands to board at home (avatar draws +30 pt to the right of this).
    static let homeDock = CGPoint(x: 0.16, y: 0.24)

    /// The two rocks at the dock (art/dockRocks.png): hanging the shimenawa between
    /// them is what lets you land. Center of the art, in north island coordinates.
    static let northDockRocks = CGPoint(x: 0.477, y: 0.729)  // in the surf below the south shore (u 31, v 70)
    /// Where the avatar stands once landed: on the dock at the land end of the pier
    /// (north island coordinates, avatar center).
    static let northDockStand = CGPoint(x: 0.567, y: 0.646)  // on the shore above the rocks (u 35, v 62)
    /// The dock's stage: the island's first, lit together with the port.
    static let northDockStageId = 101
    /// Center of the pool of light the shimenawa opens around the port (north island coordinates).
    static let northPortLight = CGPoint(x: 0.477, y: 0.667)  // u 31, v 64

    /// Voyage waypoints, in WORLD units: the boat rounds the home island's
    /// north-west shore (bending past `homeSailBend`) to `homeSailTop`, just
    /// north of the home map, before heading out to sea.
    static let homeSailTop = CGPoint(x: 0.5, y: -0.04)
    static let homeSailBend = CGPoint(x: 0.15, y: -0.05)
    /// Straight below the north island's pier, where a voyage home starts out.
    static let northSailBottom = CGPoint(x: 0.5, y: 0.90 + northIslandOffsetY)

    /// World position (screen units, home map at 0…1) of a point on an island.
    static func world(_ p: CGPoint, on island: Island) -> CGPoint {
        switch island {
        case .home: return p
        case .north: return CGPoint(x: p.x, y: p.y + northIslandOffsetY)
        }
    }
}

/// Hotaru are counted individually; the UI shows them as bottles.
/// Prices are in hotaru so bigger containers can come later without changing them.
enum HotaruEconomy {
    static let perBottle = 6
}

extension Stage {
    /// The torii art: the north island's gates are weathered white (the home
    /// island keeps its original orange ones).
    var gateSprite: String { Stage.northIslandStages.contains(self) ? "toriiGateNorth" : "toriiGate" }

    /// A north island stage is open once all its candles are lit.
    func isLit(litCandles: [Int: Int]) -> Bool {
        (litCandles[id] ?? 0) >= candlesRequired
    }

    /// Candles are lit in order: this shrine is still dark and the one before it is lit.
    func canLightCandles(litCandles: [Int: Int]) -> Bool {
        guard !isLit(litCandles: litCandles) else { return false }
        guard let i = Stage.northIslandStages.firstIndex(of: self), i > 0 else { return true }
        return Stage.northIslandStages[i - 1].isLit(litCandles: litCandles)
    }

    /// How far along one goal is, from this stage's totals.
    func progress(of goal: Goal, swings: Int, hotaru: Int) -> (have: Int, need: Int) {
        switch goal {
        case .hotaru(let need): return (min(hotaru, need), need)
        case .swings(let need): return (min(swings, need), need)
        }
    }

    /// 0…1 across all goals (each counts equally).
    func goalProgress(swings: Int, hotaru: Int) -> Double {
        guard !goals.isEmpty else { return 0 }
        let parts = goals.map { goal -> Double in
            let p = progress(of: goal, swings: swings, hotaru: hotaru)
            return Double(p.have) / Double(p.need)
        }
        return parts.reduce(0, +) / Double(parts.count)
    }

    func goalsMet(swings: Int, hotaru: Int) -> Bool {
        goals.allSatisfy { goal in
            let p = progress(of: goal, swings: swings, hotaru: hotaru)
            return p.have >= p.need
        }
    }

    /// Stages on the north island. They open by lighting candles (1 candle = 1 bottle)
    /// and clear by goals, mostly hotaru (consistent swings) rather than raw swing counts.
    static let northIslandStages: [Stage] = [
        Stage(
            id: 101,
            name: "SHORE",
            subtitle: "First light",
            description: "The shrine by the pier has waited in the dark. Bring it light.",
            swingsRequired: 100,
            cueConfig: CueConfigValues(interSwingSec: 2.0, useRandomInterval: false, randomRangeMin: 2.0, randomRangeMax: 4.0),
            mapPosition: CGPoint(x: 0.344, y: 0.594),   // south-west shore by the dock (u 25, v 57), inside the port light
            candlesRequired: 1,
            goals: [.hotaru(5)]                         // 15 clean swings at best
        ),
        Stage(
            id: 102,
            name: "GROVE",
            subtitle: "Among the trees",
            description: "Shifting rhythm under the pines. Stay ready.",
            swingsRequired: 200,
            cueConfig: CueConfigValues(interSwingSec: 1.5, useRandomInterval: true, randomRangeMin: 1.2, randomRangeMax: 2.0),
            mapPosition: CGPoint(x: 0.30, y: 0.36),
            candlesRequired: 3,
            goals: [.hotaru(8), .swings(200)]           // placeholder until the gate is built
        ),
        Stage(
            id: 103,
            name: "PLAZA",
            subtitle: "Stone and silence",
            description: "Quick cues on the old stones. Strike clean.",
            swingsRequired: 300,
            cueConfig: CueConfigValues(interSwingSec: 1.0, useRandomInterval: true, randomRangeMin: 0.8, randomRangeMax: 1.5),
            mapPosition: CGPoint(x: 0.772, y: 0.333),   // upper right of the island (u 44, v 32); was under the top bar
            candlesRequired: 3,
            goals: [.hotaru(10), .swings(300)]          // placeholder until the gate is built
        ),
    ]
}
