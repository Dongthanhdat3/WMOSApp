import AppKit

// Run with "swift Hardware.swift /path/to/output" beside the two full-bleed masters.
struct Style: Decodable {
    struct Icon: Decodable { let source: String }
    struct Composition: Decodable { let canvas: Int, cornerRadius: CGFloat }
    struct Export: Decodable { let sizes: [Int], scales: [Int] }
    let icons: [String: Icon], composition: Composition, export: Export
}
let spec = try JSONDecoder().decode(Style.self, from: Data(contentsOf: URL(fileURLWithPath: "Sixtwo.json")))
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for (name, icon) in spec.icons {
    let source = try Data(contentsOf: URL(fileURLWithPath: icon.source))
    guard let image = NSBitmapImageRep(data: source)?.cgImage,
          image.width == image.height, image.width >= spec.composition.canvas
    else { fatalError("Bad icon master: \(name)") }
    let dir = output.appendingPathComponent(name + ".iconset")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for pt in spec.export.sizes {
        for scale in spec.export.scales {
            let size = pt * scale
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
            context.interpolationQuality = .high
            let face = CALayer()
            face.frame = CGRect(x: 0, y: 0, width: size, height: size)
            face.contents = image
            face.minificationFilter = .trilinear
            face.masksToBounds = true
            face.cornerCurve = .continuous
            face.cornerRadius = spec.composition.cornerRadius * CGFloat(size) / CGFloat(spec.composition.canvas)
            face.render(in: context)
            let suffix = scale == 1 ? "" : "@\(scale)x"
            let png = dir.appendingPathComponent("icon_\(pt)x\(pt)\(suffix).png")
            try bitmap.representation(using: .png, properties: [:])!.write(to: png)
        }
    }
    let build = Process()
    build.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    build.arguments = ["-c", "icns", dir.path, "-o", output.appendingPathComponent(name + ".icns").path]
    try build.run()
    build.waitUntilExit()
    precondition(build.terminationStatus == 0)
}
