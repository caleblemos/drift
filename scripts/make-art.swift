// Bakes the things that turn up on the island (art/things), the app icon and the Live Activity's porthole from the photographs.
// Usage: swift scripts/make-art.swift [folder of new plates]   (from the repo root)
// Given a folder of <period>-<look>.png pictures, 1024 x 1536, it takes those in as the app's plates first.
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!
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

func read(_ path: String) throws -> CGImage { NSBitmapImageRep(data: try Data(contentsOf: URL(filePath: path)))!.cgImage! }

let plates = "App/Assets.xcassets/Plates"
if let folder = CommandLine.arguments.dropFirst().first {
    for period in ["dawn", "day", "dusk", "night"] {
        for look in ["clear", "partly", "overcast", "storm"] {
            let name = "\(period)-\(look)", home = "\(plates)/\(name).imageset"
            try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
            try NSBitmapImageRep(cgImage: read("\(folder)/\(name).png")).representation(using: .jpeg, properties: [.compressionFactor: 0.88])!.write(to: URL(filePath: "\(home)/\(name).jpg"))
            try #"{"images":[{"filename":"\#(name).jpg","idiom":"universal"}],"info":{"author":"xcode","version":1}}"#.write(toFile: "\(home)/Contents.json", atomically: true, encoding: .utf8)
        }
    }
}

/// A square of a plate. `tide` slides the picture's own sea up over the beach.
func square(_ name: String, _ part: CGRect, _ size: Int, tide: Bool = false) throws -> CGImage {
    let plate = try read("\(plates)/\(name).imageset/\(name).jpg")
    let c = canvas(size, opaque: true), scale = CGFloat(size) / part.width
    c.scaleBy(x: scale, y: scale)
    c.translateBy(x: -part.minX, y: -part.minY)
    draw(plate, in: CGRect(x: 0, y: 0, width: 1024, height: 1536), c)
    if tide {
        c.setAlpha(0.9)
        draw(plate.cropping(to: CGRect(x: 0, y: 932, width: 1024, height: 604))!, in: CGRect(x: 0, y: 846, width: 1024, height: 690), c)
    }
    return c.makeImage()!
}

try write(square("dusk-clear", CGRect(x: 102, y: 268, width: 800, height: 800), 1024), "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let porthole = CGRect(x: 172, y: 372, width: 660, height: 660)
try write(square("day-clear", porthole, 200), "App/Extensions/Live/Assets.xcassets/Islet.imageset/Islet.png")
try FileManager.default.createDirectory(atPath: "App/Extensions/Live/Assets.xcassets/IsletHigh.imageset", withIntermediateDirectories: true)
try write(square("day-clear", porthole, 200, tide: true), "App/Extensions/Live/Assets.xcassets/IsletHigh.imageset/IsletHigh.png")
try #"{"images":[{"filename":"IsletHigh.png","idiom":"universal"}],"info":{"author":"xcode","version":1}}"#
    .write(toFile: "App/Extensions/Live/Assets.xcassets/IsletHigh.imageset/Contents.json", atomically: true, encoding: .utf8)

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
    let name = String(file.dropLast(4)), size = name == "lighthouse" ? 520 : 360
    let thing = trimmed(try read("art/things/\(file)"))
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
