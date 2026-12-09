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
    // North island positions are pixels (u, v) on the Tsuba island art
    // (art/tsubashimaSprite.png, 64×96), converted by `northPixel`.
    static let northBoat = northPixel(6, 77)                // moored left of the dock rocks (south-west)
    /// Off the south-west shore, where the long voyage leg ends before gliding in to the dock.
    static let northOffshore = northPixel(12, 88)
    /// Where the lit sea route north ends (north island coordinates); the island
    /// past it stays dark until a shimenawa is hung at the dock.
    static let northMistY: CGFloat = northPixel(0, 82).y     // just below the moored boat
    /// Where the avatar stands to board at home (avatar draws +30 pt to the right of this).
    static let homeDock = CGPoint(x: 0.16, y: 0.24)

    /// The two rocks at the dock (art/dockRocks.png): hanging the shimenawa between
    /// them is what lets you land. Center of the art, in north island coordinates.
    static let northDockRocks = northPixel(19, 71)          // in the surf off the south-west shore
    /// Stepping ashore: on the sand above the rocks (north island coordinates, avatar center).
    static let northDockStand = northPixel(21, 65)
    /// Where the avatar walks to after stepping ashore: up on the island, left of SHORE.
    static let northUpStand = northPixel(22, 61)
    /// The dock's stage: the island's first, lit together with the port.
    static let northDockStageId = 101
    /// Center of the pool of light the shimenawa opens around the port (north island coordinates).
    static let northPortLight = northPixel(22, 63)

    /// The island (user's design, 2026-12-08): land west; rocks east of SHORE close the
    /// south shore; the campaign snowman in the middle-west; the FOREST right below the
    /// volcano blocks the way up until enough logs are cut there; then the VOLCANO stage.
    /// Stages: SHORE → VOLCANO (RIDGE and the east gate were removed).
    static let northForest = northPixel(24, 37)             // right below the volcano (left of the pool): blocks the way up
    /// The campaign (the snowman in winter) on the middle-west, reachable from SHORE.
    static let northCampaign = northPixel(16, 49)
    static let northVolcano = northPixel(35, 26)
    static let northRockPile = northPixel(47, 51)           // east of SHORE: closes the south shore (raised by its height, 2026-12-09)
    /// Logs cut in the forest (in total, not spent) that clear the path north.
    static let northPathCost = 10

    /// Where the avatar stands at each north island place (tap once to walk there,
    /// again to enter). Keys: stage ids as strings, and "forest".
    static let northStands: [String: CGPoint] = [
        "101": northPixel(22, 61),       // left of SHORE (also where the walk up from the dock ends)
        "campaign": northPixel(26, 50),  // right of the snowman (left of it is the shore)
        "forest": northPixel(12, 41),    // at the forest's west edge (where the way up is blocked)
        "105": northPixel(40, 36),       // below the volcano
        "103": northPixel(43, 43),       // left of the east gate
    ]
    /// A broken boat off the north-east shore (placeholder): logs will mend it someday.
    static let northWreck = northPixel(57, 28)

    /// Voyage waypoints, in WORLD units: the boat rounds the home island's
    /// north-west shore (bending past `homeSailBend`) to `homeSailTop`, just
    /// north of the home map, before heading out to sea.
    static let homeSailTop = CGPoint(x: 0.5, y: -0.04)
    static let homeSailBend = CGPoint(x: 0.15, y: -0.05)
    /// Straight below the north island's pier, where a voyage home starts out.
    static let northSailBottom = CGPoint(x: northPixel(14, 92).x, y: northPixel(14, 92).y + northIslandOffsetY)

    /// The north island art is drawn at this fraction of the map's height, around
    /// `northArtAnchor`, so the whole island shows with ocean on both sides.
    /// 0.74 ≈ 6 pt per art pixel on an iPhone 17 (map area 402×778 pt inside the safe area).
    static let northArtScale: CGFloat = 0.74
    static let northArtAnchor = CGPoint(x: 0.5, y: 0.5)

    /// A pixel (u, v) on the 64×96 Tsuba island art → north island coordinates (screen units).
    /// The art fills the map's height inside the safe area (centered; 402×778 pt reference,
    /// iPhone 17), then is scaled by `northArtScale` around `northArtAnchor`. The image in
    /// MainMapView must use the same frame (no ignoresSafeArea), or everything drifts.
    static func northPixel(_ u: CGFloat, _ v: CGFloat) -> CGPoint {
        let w: CGFloat = 402, h: CGFloat = 778
        let fx = (u * h / 96 - (h * 64 / 96 - w) / 2) / w
        let fy = v / 96
        return CGPoint(x: northArtAnchor.x + (fx - northArtAnchor.x) * northArtScale,
                       y: northArtAnchor.y + (fy - northArtAnchor.y) * northArtScale)
    }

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

    /// The stage before this one on the north island (nil for the first).
    var previousNorthStage: Stage? {
        guard let i = Stage.northIslandStages.firstIndex(of: self), i > 0 else { return nil }
        return Stage.northIslandStages[i - 1]
    }

    /// North island rule (user, 2026-12-08): a stage OPENS with bottles (its candles, one
    /// bottle each) and is COMPLETED by its swings. Candles can be lit once this shrine is
    /// still dark and the stage before it is completed.
    func canLightCandles(litCandles: [Int: Int], swings: [Int: Int], hotaru: [Int: Int]) -> Bool {
        guard !isLit(litCandles: litCandles) else { return false }
        // The volcano skips the order (user, 2026-12-09): reaching it through the forest
        // and its 10 bottles are enough, SHORE needn't be completed
        guard id != 105, let prev = previousNorthStage else { return true }
        return prev.goalsMet(swings: swings[prev.id] ?? 0, hotaru: hotaru[prev.id] ?? 0)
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
    /// The forest on the north island's south-west: the log stage. No candles and no
    /// clear goal for now: straight cuts on cue earn logs (later: wood for a bigger ship).
    /// Not a torii gate, so it isn't in northIslandStages.
    static let forest = Stage(
        id: 104,
        name: "FOREST",
        subtitle: "Straight cuts",
        description: "Cut straight down. A clean cut splits the log, and you keep the wood.",
        swingsRequired: 0,
        cueConfig: CueConfigValues(interSwingSec: 2.0, useRandomInterval: false, randomRangeMin: 2.0, randomRangeMax: 4.0),
        mapPosition: WorldLayout.northForest
    )

    static let northIslandStages: [Stage] = [
        Stage(
            id: 101,
            name: "SHORE",
            subtitle: "First light",
            description: "The shrine by the pier has waited in the dark. Bring it light.",
            swingsRequired: 100,
            cueConfig: CueConfigValues(interSwingSec: 2.0, useRandomInterval: false, randomRangeMin: 2.0, randomRangeMax: 4.0),
            mapPosition: WorldLayout.northPixel(35, 57),  // the green south tip
            candlesRequired: 1,                         // open: 1 bottle
            goals: [.swings(30)]                        // complete: 30 swings
        ),
        Stage(
            id: 105,
            name: "VOLCANO",
            subtitle: "Heat and patience",
            description: "The mountain smoulders. Keep your rhythm through the heat.",
            swingsRequired: 250,
            cueConfig: CueConfigValues(interSwingSec: 1.5, useRandomInterval: true, randomRangeMin: 1.0, randomRangeMax: 2.0),
            mapPosition: WorldLayout.northVolcano,      // on the north rim; drawn as the volcano, not a gate
            candlesRequired: 10,                        // open: 10 bottles
            goals: [.swings(250)]                       // complete: 250 swings
        ),
        Stage(
            id: 103,
            name: "PLAZA",
            subtitle: "Stone and silence",
            description: "Quick cues on the old stones. Strike clean.",
            swingsRequired: 300,
            cueConfig: CueConfigValues(interSwingSec: 1.0, useRandomInterval: true, randomRangeMin: 0.8, randomRangeMax: 1.5),
            mapPosition: WorldLayout.northPixel(52, 40),  // the east side, past the volcano
            candlesRequired: 12,                        // open: 12 bottles
            goals: [.swings(300)]                       // complete: 300 swings
        ),
    ]
}
