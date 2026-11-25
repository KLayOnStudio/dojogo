// Placeholder pixel-art generator for DojoGo (temporary art until the real sprites are drawn).
// Usage: swift tools/make_sprites.swift dojogo/Assets.xcassets
// Writes <name>.imageset folders (PNG at 1x/2x/3x, nearest-neighbor) + Contents.json.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let assets = URL(fileURLWithPath: CommandLine.arguments[1])

struct RGBA { var r, g, b, a: UInt8 }
func hex(_ s: String, _ a: UInt8 = 255) -> RGBA {
    let v = UInt32(s.dropFirst(), radix: 16)!
    return RGBA(r: UInt8(v >> 16 & 0xFF), g: UInt8(v >> 8 & 0xFF), b: UInt8(v & 0xFF), a: a)
}

/// Pixel grid → PNG scaled by `scale` (nearest neighbor).
func png(_ grid: [[RGBA?]], scale: Int, to url: URL) {
    let h = grid.count, w = grid[0].count
    let W = w * scale, H = h * scale
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for y in 0..<h {
        for x in 0..<w {
            guard let c = grid[y][x] else { continue }
            ctx.setFillColor(red: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255,
                             blue: CGFloat(c.b) / 255, alpha: CGFloat(c.a) / 255)
            ctx.fill(CGRect(x: x * scale, y: (h - 1 - y) * scale, width: scale, height: scale))
        }
    }
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
}

/// Writes an imageset. `base` is the 1x pixel scale (e.g. 3 means 1x is drawn 3× the grid).
/// Hand-drawn art in art/<name>.png wins: never overwrite it (see tools/import_art.swift).
let artDir = assets.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("art")
func hasArt(_ name: String) -> Bool {
    FileManager.default.fileExists(atPath: artDir.appendingPathComponent("\(name).png").path)
}

func imageset(_ name: String, _ grid: [[RGBA?]], base: Int = 1, scales: [Int] = [1, 2, 3]) {
    if hasArt(name) {
        print("skip \(name) (art/\(name).png exists)")
        return
    }
    let dir = assets.appendingPathComponent("\(name).imageset")
    try? FileManager.default.removeItem(at: dir)
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var images: [String] = []
    for s in scales {
        let file = "\(name)@\(s)x.png"
        png(grid, scale: base * s, to: dir.appendingPathComponent(file))
        images.append("""
            { "filename" : "\(file)", "idiom" : "universal", "scale" : "\(s)x" }
        """)
    }
    let json = """
    {
      "images" : [
    \(images.joined(separator: ",\n"))
      ],
      "info" : { "author" : "xcode", "version" : 1 },
      "properties" : { "preserves-vector-representation" : false }
    }
    """
    try! json.write(to: dir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    print("wrote \(name) (\(grid[0].count)×\(grid.count))")
}

func ascii(_ rows: [String], _ palette: [Character: RGBA]) -> [[RGBA?]] {
    rows.map { row in row.map { palette[$0] } }
}

// MARK: - Small sprites

let hotaru = ascii([
    "..d.d..",
    "...k...",
    "..kKk..",
    ".wYYYw.",
    ".wYYYw.",
    "..YYY..",
    "...Y...",
], ["d": hex("#2B2B2B"), "k": hex("#3A3530"), "K": hex("#C04A2A"),
    "Y": hex("#D9FF40"), "w": hex("#E8F0F0", 150)])
imageset("hotaruSprite", hotaru)

let bottle = ascii([
    "...cccc...",
    "...cCCc...",
    "....gg....",
    "...g..g...",
    "..g....g..",
    ".g......g.",
    ".g......g.",
    ".g......g.",
    ".g......g.",
    ".g......g.",
    ".g......g.",
    ".g......g.",
    ".gs.....g.",
    "..gggggg..",
], ["c": hex("#8B5A2B"), "C": hex("#A8743F"), "g": hex("#CFE8E8", 230), "s": hex("#FFFFFF", 200)])
imageset("bottleSprite", bottle)

let candle = ascii([
    "..k...",
    "..k...",
    ".wwwW.",
    ".wwwW.",
    ".wwwW.",
    ".wwwW.",
    ".wwwW.",
    ".wwwW.",
    ".wwwW.",
    ".wwwW.",
    ".wwwW.",
    ".wwwW.",
    "bbbbbb",
    ".BBBB.",
], ["k": hex("#2A2420"), "w": hex("#EFE3C8"), "W": hex("#CDBE9E"),
    "b": hex("#8C6B3A"), "B": hex("#6B5030")])
imageset("candleSprite", candle)

let omamori = ascii([
    "....yy....",
    "...y..y...",
    "....yy....",
    "..rrrrrr..",
    ".rrrrrrrr.",
    ".rRRRRRRr.",
    ".rrYYYYrr.",
    ".rrYyyYrr.",
    ".rrYYYYrr.",
    ".rrrrrrrr.",
    ".rrrrrrrr.",
    ".rRRRRRRr.",
    ".rrrrrrrr.",
    "..rrrrrr..",
], ["y": hex("#E8C24A"), "Y": hex("#E8C24A"), "r": hex("#B8322A"), "R": hex("#D2483D")])
imageset("omamoriSprite", omamori)

// Shimenawa: twisted rope with three shide (paper zigzags)
var shimenawa = [[RGBA?]](repeating: [RGBA?](repeating: nil, count: 32), count: 10)
for y in 0..<3 {
    for x in 0..<32 {
        let edge = (y == 0 || y == 2) && (x == 0 || x == 31)
        if edge { continue }
        shimenawa[y][x] = (x + y) % 4 < 2 ? hex("#C9A86A") : hex("#A9874B")
    }
}
for sx in [6, 15, 24] {
    for y in 3..<10 {
        let off = (y % 2 == 0) ? 0 : 1
        shimenawa[y][sx + off] = hex("#F4F1E8")
        shimenawa[y][sx + off + 1] = hex("#DCD8CC")
    }
}
imageset("shimenawaSprite", shimenawa)

// Small boat with a bow lantern (unlit / lit)
let kobuneRows = [
    "................................",
    "................................",
    "........................pp......",
    "........................p.......",
    "........................p.......",
    "......................LLLL......",
    ".....................LllllL.....",
    ".....................LllllL.....",
    ".....................LllllL.....",
    "......................LLLL......",
    "........................p.......",
    "........................p.......",
    "........................p.......",
    "........................p.......",
    ".........a..............p.......",
    "..........a.............p.......",
    "...........a...........pp.......",
    ".HHHHHHHHHHHHHHHHHHHHHHHHHHHHH..",
    "..hhhhhhhhhhhhhhhhhhhhhhhhhhhh..",
    "...HHHHHHHHHHHHHHHHHHHHHHHHHH...",
    "....hhhhhhhhhhhhhhhhhhhhhhhh....",
    "......HHHHHHHHHHHHHHHHHHHH......",
    "...ww......ww......ww.....ww....",
    "................................",
]
let kobuneBase: [Character: RGBA] = ["p": hex("#8B6B4A"), "L": hex("#6B2E22"), "a": hex("#B08A5A"),
                                     "H": hex("#7A4E2D"), "h": hex("#5C3A22"), "w": hex("#A8C8D0")]
var unlit = kobuneBase; unlit["l"] = hex("#5A5246")
var lit = kobuneBase; lit["l"] = hex("#FFB347")
imageset("kobuneSprite", ascii(kobuneRows, unlit))
imageset("kobuneLitSprite", ascii(kobuneRows, lit))

// Furoshiki bundle (item bag icon)
let furoshiki = ascii([
    "......kk......",
    ".....kKKk.....",
    "....kK..Kk....",
    ".....kKKk.....",
    "....bbkkbb....",
    "..bbbbbbbbbb..",
    ".bbbwbbbbwbbb.",
    ".bbbbbbbbbbbb.",
    "bbwbbbbwbbbbwb",
    "bbbbbbbbbbbbbb",
    "bbbbwbbbbbwbbb",
    ".bbbbbbbbbbbb.",
    ".BbbbbwbbbbbB.",
    "..BBBBBBBBBB..",
], ["k": hex("#2F3C7E"), "K": hex("#4A5BB0"), "b": hex("#3E4FA0"), "B": hex("#2A3670"), "w": hex("#E9E6DA")])
imageset("furoshikiSprite", furoshiki)

// MARK: - New island map (64×96 grid, 1x drawn at 16 px per cell like MapVer0)

struct LCG {
    var s: UInt64
    mutating func next() -> Double {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Double(s >> 11) / Double(1 << 53)
    }
}
var rng = LCG(s: 42)

let GW = 64, GH = 96
// Land = union of ellipses (cx, cy, rx, ry), plus a little edge noise
let blobs: [(Double, Double, Double, Double)] = [
    (32, 46, 19, 26), (24, 30, 12, 13), (41, 62, 14, 15), (30, 70, 13, 11), (38, 26, 10, 10),
]
// Lift and shrink: the pier must sit well above the app's bottom navigation bar
func lift(_ b: (Double, Double, Double, Double)) -> (Double, Double, Double, Double) {
    (32 + (b.0 - 32) * 0.9, 6 + (b.1 - 14) * 0.85, b.2 * 0.9, b.3 * 0.85)
}
let lifted = blobs.map(lift)
var land = [[Bool]](repeating: [Bool](repeating: false, count: GW), count: GH)
for y in 0..<GH {
    for x in 0..<GW {
        let inside = lifted.contains { b in
            let dx = (Double(x) - b.0) / b.2, dy = (Double(y) - b.1) / b.3
            return dx * dx + dy * dy < 1 + (rng.next() - 0.5) * 0.12
        }
        land[y][x] = inside
    }
}
func dist(toLand x: Int, _ y: Int, _ r: Int) -> Bool {
    for dy in -r...r { for dx in -r...r {
        let xx = x + dx, yy = y + dy
        if xx >= 0, yy >= 0, xx < GW, yy < GH, land[yy][xx] { return true }
    } }
    return false
}
func edge(_ x: Int, _ y: Int) -> Bool {
    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
        let xx = x + dx, yy = y + dy
        if xx < 0 || yy < 0 || xx >= GW || yy >= GH || !land[yy][xx] { return true }
    }
    return false
}

let deep = hex("#4A6870"), deep2 = hex("#46636B"), shallow = hex("#6D847F"), shallow2 = hex("#678079")
let sand = hex("#C5B065"), sand2 = hex("#BFB063")
let grass = hex("#848839"), grass2 = hex("#7C8236"), tree = hex("#5E6E2E"), tree2 = hex("#4F5F28")
let rim = hex("#5C6E2C"), path = hex("#C9B46E"), stone = hex("#8E8C84"), stone2 = hex("#76746C")
let plank = hex("#7A5432"), plank2 = hex("#5E3F25")

var map = [[RGBA?]](repeating: [RGBA?](repeating: deep, count: GW), count: GH)
for y in 0..<GH {
    for x in 0..<GW {
        let checker = (x + y) % 2 == 0
        if land[y][x] {
            map[y][x] = edge(x, y) ? (checker ? sand : sand2) : (checker ? grass : grass2)
        } else if dist(toLand: x, y, 2) {
            map[y][x] = checker ? shallow : shallow2
        } else {
            map[y][x] = rng.next() < 0.08 ? deep2 : deep
        }
    }
}
// Second sand ring + grass rim line for depth
for y in 1..<GH - 1 {
    for x in 1..<GW - 1 where land[y][x] && !edge(x, y) {
        let nearEdge = [(1, 0), (-1, 0), (0, 1), (0, -1)].contains { d in edge(x + d.0, y + d.1) && land[y + d.1][x + d.0] }
        if nearEdge { map[y][x] = rng.next() < 0.5 ? sand2 : rim }
    }
}
// Tree clusters
for _ in 0..<26 {
    let cx = Int(rng.next() * Double(GW)), cy = Int(rng.next() * Double(GH))
    guard land[cy][cx] else { continue }
    for dy in -1...1 { for dx in -1...1 {
        let x = cx + dx, y = cy + dy
        if x >= 0, y >= 0, x < GW, y < GH, land[y][x], !edge(x, y), abs(dx) + abs(dy) < 2 {
            map[y][x] = (dx == 0 && dy == 0) ? tree2 : tree
        }
    } }
}
// Stone shrine plaza near the north
for y in 11...15 { for x in 29...36 { map[y][x] = (x + y) % 2 == 0 ? stone : stone2 } }
// Winding path from the pier (south) up to the plaza
let pierRow = (0..<GH).last { land[$0][33] }!
var px = 33.0
for y in stride(from: pierRow, through: 16, by: -1) {
    px += sin(Double(y) * 0.18) * 0.6
    let x = Int(px.rounded())
    for xx in x...(x + 1) where land[y][xx] { map[y][xx] = path }
}
// Pier into the south sea
let pierTop = pierRow - 1
for y in pierTop..<(pierTop + 8) {
    for x in 32...34 { map[y][x] = (y % 2 == 0) ? plank : plank2 }
}
// Superseded by the hand-drawn Tsuba island (art/tsubashimaSprite.png); kept for reference only
// imageset("newIslandMap", map, base: 16, scales: [1])
print("pier top row:", pierTop)
