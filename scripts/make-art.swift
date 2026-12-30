// Bakes the island (art/palms.png on a low beach), the things that turn up on it (art/things) and the app icon.
// Usage: swift scripts/make-art.swift   (from the repo root)
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}
func gradient(_ stops: [(CGColor, CGFloat)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map(\.0) as CFArray, locations: stops.map(\.1))!
}
/// A bitmap whose y runs downward.
func canvas(_ size: Int, opaque: Bool) -> CGContext {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)!
    c.interpolationQuality = .high
    c.translateBy(x: 0, y: CGFloat(size))
    c.scaleBy(x: 1, y: -1)
    return c
}
func draw(_ image: CGImage, in rect: CGRect, _ c: CGContext) {
    c.saveGState()
    c.translateBy(x: rect.minX, y: rect.maxY)
    c.scaleBy(x: 1, y: -1)
    c.draw(image, in: CGRect(origin: .zero, size: rect.size))
    c.restoreGState()
}
func write(_ image: CGImage, _ path: String) throws {
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(filePath: path))
}

let palms = NSBitmapImageRep(data: try Data(contentsOf: URL(filePath: "art/palms.png")))!.cgImage!

func island() -> CGImage {
    let c = canvas(1536, opaque: false)
    // The generated sand is a steep cone, so only its top is kept and the beach is drawn wide and low.
    let beach = CGMutablePath()
    beach.move(to: CGPoint(x: -40, y: 1300))
    beach.addCurve(to: CGPoint(x: 560, y: 946), control1: CGPoint(x: 200, y: 1120), control2: CGPoint(x: 360, y: 946))
    beach.addLine(to: CGPoint(x: 1010, y: 946))
    beach.addCurve(to: CGPoint(x: 1576, y: 1300), control1: CGPoint(x: 1200, y: 946), control2: CGPoint(x: 1340, y: 1120))
    beach.addLine(to: CGPoint(x: 1576, y: 1536))
    beach.addLine(to: CGPoint(x: -40, y: 1536))
    beach.closeSubpath()
    c.saveGState()
    c.addPath(beach)
    c.clip()
    c.drawLinearGradient(gradient([(rgb(0xFFE3B5), 0), (rgb(0xF8CF98), 0.55), (rgb(0xE9B67E), 1)]), start: CGPoint(x: 560, y: 930), end: CGPoint(x: 800, y: 1536), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.drawLinearGradient(gradient([(rgb(0xB9784A, 0), 0), (rgb(0xB9784A, 0.28), 1)]), start: CGPoint(x: 1000, y: 1000), end: CGPoint(x: 1560, y: 1180), options: [.drawsAfterEndLocation])
    c.restoreGState()
    // Gone before it reaches the edge of the picture, so no straight side shows through the water.
    c.saveGState()
    c.setBlendMode(.destinationIn)
    c.drawLinearGradient(gradient([(rgb(0, 1), 0), (rgb(0, 0), 1)]), start: CGPoint(x: 0, y: 1130), end: CGPoint(x: 0, y: 1290), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()

    let top = canvas(1536, opaque: false)
    draw(palms, in: CGRect(x: 0, y: 0, width: 1536, height: 1536), top)
    top.setBlendMode(.destinationIn)
    top.drawLinearGradient(gradient([(rgb(0, 1), 0), (rgb(0, 0), 1)]), start: CGPoint(x: 0, y: 952), end: CGPoint(x: 0, y: 1010), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    draw(top.makeImage()!, in: CGRect(x: 0, y: 0, width: 1536, height: 1536), c)
    return c.makeImage()!
}

func wave(_ y: CGFloat, _ height: CGFloat, _ phase: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 0, y: 1024))
    for x in stride(from: 0.0, through: 1024, by: 8) { path.addLine(to: CGPoint(x: x, y: y + height * sin(x / 1024 * .pi * 2.6 + phase))) }
    path.addLine(to: CGPoint(x: 1024, y: 1024))
    path.closeSubpath()
    return path
}

func icon(_ island: CGImage) -> CGImage {
    let c = canvas(1024, opaque: true)
    c.drawLinearGradient(gradient([(rgb(0x7FD6DE), 0), (rgb(0xCDF0EA), 0.45), (rgb(0xFFE9CF), 0.72)]), start: .zero, end: CGPoint(x: 0, y: 1024), options: [.drawsAfterEndLocation])
    c.setFillColor(rgb(0xFFFFFF, 0.35))
    c.fillEllipse(in: CGRect(x: 232, y: 142, width: 560, height: 560))
    c.setFillColor(rgb(0xFFF6E4))
    c.fillEllipse(in: CGRect(x: 292, y: 202, width: 440, height: 440))
    draw(island, in: CGRect(x: 32, y: 34, width: 960, height: 960), c)
    for (path, from, to) in [(wave(704, 16, 0.4), rgb(0x57CFC6, 0.78), rgb(0x1FA7A6)), (wave(778, 20, 2.3), rgb(0x1A9BA0, 0.92), rgb(0x0C6F80)),
                             (wave(872, 18, 4.4), rgb(0x0E7888), rgb(0x0A4F63))] {
        c.saveGState()
        c.addPath(path)
        c.clip()
        c.drawLinearGradient(gradient([(from, 0), (to, 1)]), start: CGPoint(x: 0, y: path.boundingBox.minY), end: CGPoint(x: 0, y: 1024), options: [])
        c.restoreGState()
    }
    return c.makeImage()!
}

let baked = island()
let small = canvas(1100, opaque: false)
draw(baked, in: CGRect(x: 0, y: 0, width: 1100, height: 1100), small)
try write(small.makeImage()!, "App/Assets.xcassets/Island.imageset/Island.png")
try write(icon(baked), "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let islet = canvas(200, opaque: false)
draw(baked, in: CGRect(x: 0, y: 0, width: 200, height: 200), islet)
try write(islet.makeImage()!, "App/Extensions/Live/Assets.xcassets/Islet.imageset/Islet.png")

/// The part of a picture that isn't see-through.
func trimmed(_ image: CGImage) -> CGImage {
    let w = image.width, h = image.height
    var alpha = [UInt8](repeating: 0, count: w * h)
    let c = CGContext(data: &alpha, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)!
    c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let seen = alpha.indices.filter { alpha[$0] > 24 }
    let xs = seen.map { $0 % w }, ys = seen.map { $0 / w }
    return image.cropping(to: CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()! + 1, height: ys.max()! - ys.min()! + 1))!
}

for file in try FileManager.default.contentsOfDirectory(atPath: "art/things").sorted() where file.hasSuffix(".png") {
    let name = String(file.dropLast(4)), size = name == "lighthouse" ? 480 : 300
    let thing = trimmed(NSBitmapImageRep(data: try Data(contentsOf: URL(filePath: "art/things/\(file)")))!.cgImage!)
    let scale = CGFloat(size) / CGFloat(max(thing.width, thing.height))
    let width = CGFloat(thing.width) * scale, height = CGFloat(thing.height) * scale
    let c = canvas(size, opaque: false)
    // Standing on the bottom edge, so the app only needs to know where its foot goes.
    draw(thing, in: CGRect(x: (CGFloat(size) - width) / 2, y: CGFloat(size) - height, width: width, height: height), c)
    let folder = "App/Assets.xcassets/Things/\(name).imageset"
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try write(c.makeImage()!, "\(folder)/\(name).png")
    try #"{"images":[{"filename":"\#(name).png","idiom":"universal"}],"info":{"author":"xcode","version":1}}"#.write(toFile: "\(folder)/Contents.json", atomically: true, encoding: .utf8)
}
