// Imports hand-drawn pixel art from art/ into the asset catalog.
// Usage: swift tools/import_art.swift            (from the repo root)
//
// For each art/<name>.png (1× pixel art at its grid size, e.g. 32×32), writes
// dojogo/Assets.xcassets/<name>.imageset with 1×/2×/3× PNGs scaled by whole
// numbers with nearest neighbor, so pixels stay sharp. The art/ folder is the
// source of truth: tools/make_sprites.swift and tools/make_avatar_layers.py
// skip any image that has a file here, so re-running them never overwrites art.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let artDir = root.appendingPathComponent("art")
let assets = root.appendingPathComponent("dojogo/Assets.xcassets")

func load(_ url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

func write(_ image: CGImage, scale: Int, to url: URL) {
    let w = image.width * scale, h = image.height * scale
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .none
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
}

let files = (try? FileManager.default.contentsOfDirectory(at: artDir, includingPropertiesForKeys: nil)) ?? []
let pngs = files.filter { $0.pathExtension.lowercased() == "png" }.sorted { $0.path < $1.path }
if pngs.isEmpty { print("No PNGs in art/") }

for png in pngs {
    let name = png.deletingPathExtension().lastPathComponent
    guard let image = load(png) else {
        print("✗ \(name): couldn't read")
        continue
    }
    let dir = assets.appendingPathComponent("\(name).imageset")
    try? FileManager.default.removeItem(at: dir)
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var entries: [String] = []
    for s in [1, 2, 3] {
        let file = "\(name)@\(s)x.png"
        write(image, scale: s, to: dir.appendingPathComponent(file))
        entries.append("    { \"filename\" : \"\(file)\", \"idiom\" : \"universal\", \"scale\" : \"\(s)x\" }")
    }
    let json = """
    {
      "images" : [
    \(entries.joined(separator: ",\n"))
      ],
      "info" : { "author" : "xcode", "version" : 1 },
      "properties" : { "preserves-vector-representation" : false }
    }
    """
    try! json.write(to: dir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    print("✓ \(name) (\(image.width)×\(image.height) → 1x/2x/3x)")
}
