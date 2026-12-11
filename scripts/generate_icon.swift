// SPDX-License-Identifier: MIT
import AppKit
import Foundation

struct IconSpec {
    let filename: String
    let pixelSize: Int
}

let iconSpecs: [IconSpec] = [
    IconSpec(filename: "icon_16x16.png", pixelSize: 16),
    IconSpec(filename: "icon_16x16@2x.png", pixelSize: 32),
    IconSpec(filename: "icon_32x32.png", pixelSize: 32),
    IconSpec(filename: "icon_32x32@2x.png", pixelSize: 64),
    IconSpec(filename: "icon_128x128.png", pixelSize: 128),
    IconSpec(filename: "icon_128x128@2x.png", pixelSize: 256),
    IconSpec(filename: "icon_256x256.png", pixelSize: 256),
    IconSpec(filename: "icon_256x256@2x.png", pixelSize: 512),
    IconSpec(filename: "icon_512x512.png", pixelSize: 512),
    IconSpec(filename: "icon_512x512@2x.png", pixelSize: 1024)
]

func srgbColor(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1.0) -> CGColor {
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    return CGColor(colorSpace: space, components: [red / 255.0, green / 255.0, blue / 255.0, alpha])!
}

func renderIconPNG(pixelSize: Int) throws -> Data {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "GenerateIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create bitmap representation"])
    }

    rep.size = NSSize(width: pixelSize, height: pixelSize)

    guard let nsContext = NSGraphicsContext(bitmapImageRep: rep) else {
        throw NSError(domain: "GenerateIcon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to create graphics context"])
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsContext
    defer { NSGraphicsContext.restoreGraphicsState() }

    let cg = nsContext.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)
    cg.interpolationQuality = .high

    // Scale virtual 1024x1024 canvas to target pixel dimensions deterministically.
    let scale = CGFloat(pixelSize) / 1024.0
    cg.scaleBy(x: scale, y: scale)

    let squircleRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let cornerRadius: CGFloat = 186
    let squirclePath = CGPath(
        roundedRect: squircleRect,
        cornerWidth: cornerRadius,
        cornerHeight: cornerRadius,
        transform: nil
    )

    // Outer drop shadow for macOS icon depth.
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -14),
        blur: 28,
        color: srgbColor(11, 18, 32, 0.36)
    )
    cg.addPath(squirclePath)
    cg.setFillColor(srgbColor(11, 18, 32, 1.0))
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle and paint dark-to-bright blue gradient matching assets/micu-banner.svg.
    cg.saveGState()
    cg.addPath(squirclePath)
    cg.clip()

    let bgColors = [
        srgbColor(11, 18, 32),    // #0B1220
        srgbColor(23, 37, 84),    // #172554
        srgbColor(37, 99, 235),   // #2563EB
        srgbColor(56, 189, 248)   // #38BDF8
    ] as CFArray
    let bgLocations: [CGFloat] = [0.0, 0.32, 0.72, 1.0]
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: bgLocations) {
        cg.drawLinearGradient(
            gradient,
            start: CGPoint(x: 140, y: 120),
            end: CGPoint(x: 884, y: 904),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    // Subtle top-left radial glow for dimensional glass depth.
    let glowColors = [
        srgbColor(125, 211, 252, 0.24),
        srgbColor(56, 189, 248, 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        cg.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: 340, y: 760),
            startRadius: 0,
            endCenter: CGPoint(x: 340, y: 760),
            endRadius: 560,
            options: [.drawsBeforeStartLocation]
        )
    }

    // Subtle waveform accent bars flanking the microphone.
    let waveBars: [(x: CGFloat, height: CGFloat, alpha: CGFloat)] = [
        (224, 108, 0.26),
        (276, 196, 0.38),
        (328, 140, 0.30),
        (670, 140, 0.30),
        (722, 196, 0.38),
        (774, 108, 0.26)
    ]
    for bar in waveBars {
        let barRect = CGRect(
            x: bar.x,
            y: 512 - bar.height / 2.0,
            width: 26,
            height: bar.height
        )
        let barPath = CGPath(roundedRect: barRect, cornerWidth: 13, cornerHeight: 13, transform: nil)
        cg.addPath(barPath)
        cg.setFillColor(srgbColor(224, 242, 254, bar.alpha))
        cg.fillPath()
    }

    // Crisp white microphone icon with unified drop shadow for clean separation.
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -8),
        blur: 18,
        color: srgbColor(11, 18, 32, 0.28)
    )
    cg.beginTransparencyLayer(auxiliaryInfo: nil)

    let white = srgbColor(255, 255, 255, 1.0)
    cg.setFillColor(white)
    cg.setStrokeColor(white)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)

    // Mic capsule
    let capsuleRect = CGRect(x: 442, y: 454, width: 140, height: 260)
    let capsulePath = CGPath(roundedRect: capsuleRect, cornerWidth: 70, cornerHeight: 70, transform: nil)
    cg.addPath(capsulePath)
    cg.fillPath()

    // Mic cradle arc (bottom half-circle around capsule)
    let strokeWidth: CGFloat = 34
    cg.setLineWidth(strokeWidth)

    let cradlePath = CGMutablePath()
    cradlePath.addArc(
        center: CGPoint(x: 512, y: 524),
        radius: 132,
        startAngle: .pi,
        endAngle: 0,
        clockwise: false
    )
    cg.addPath(cradlePath)
    cg.strokePath()

    // Vertical stem & base bar
    cg.move(to: CGPoint(x: 512, y: 392))
    cg.addLine(to: CGPoint(x: 512, y: 304))
    cg.move(to: CGPoint(x: 424, y: 304))
    cg.addLine(to: CGPoint(x: 600, y: 304))
    cg.strokePath()

    cg.endTransparencyLayer()
    cg.restoreGState()

    // Crisp inner border highlight along the squircle edge.
    let innerRect = squircleRect.insetBy(dx: 3, dy: 3)
    let innerPath = CGPath(
        roundedRect: innerRect,
        cornerWidth: cornerRadius - 3,
        cornerHeight: cornerRadius - 3,
        transform: nil
    )
    cg.addPath(innerPath)
    cg.setStrokeColor(srgbColor(255, 255, 255, 0.24))
    cg.setLineWidth(6)
    cg.strokePath()

    cg.restoreGState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "GenerateIcon", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    return pngData
}

func resolveProjectRoot() -> URL {
    let fileManager = FileManager.default
    let cwdURL = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
    if fileManager.fileExists(atPath: cwdURL.appendingPathComponent("Resources").path) {
        return cwdURL
    }
    let scriptURL = URL(fileURLWithPath: #filePath).standardizedFileURL
    return scriptURL.deletingLastPathComponent().deletingLastPathComponent()
}

func main() throws {
    let fileManager = FileManager.default
    let projectRoot = resolveProjectRoot()
    let outputURL = projectRoot.appendingPathComponent("Resources/AppIcon.icns")

    try fileManager.createDirectory(
        at: outputURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )

    let tempRoot = fileManager.temporaryDirectory
        .appendingPathComponent("micu-icon-\(UUID().uuidString)", isDirectory: true)
    let iconsetURL = tempRoot.appendingPathComponent("AppIcon.iconset", isDirectory: true)

    try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
    defer {
        try? fileManager.removeItem(at: tempRoot)
    }

    for spec in iconSpecs {
        let data = try renderIconPNG(pixelSize: spec.pixelSize)
        let targetURL = iconsetURL.appendingPathComponent(spec.filename)
        try data.write(to: targetURL, options: .atomic)
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]

    let errorPipe = Pipe()
    process.standardError = errorPipe
    try process.run()
    process.waitUntilExit()

    if process.terminationStatus != 0 {
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let errorMessage = String(data: errorData, encoding: .utf8) ?? "Unknown iconutil error"
        throw NSError(
            domain: "GenerateIcon",
            code: Int(process.terminationStatus),
            userInfo: [NSLocalizedDescriptionKey: "iconutil failed: \(errorMessage)"]
        )
    }

    print("Generated \(outputURL.path)")
}

do {
    try main()
} catch {
    fputs("Error: \(error.localizedDescription)\n", stderr)
    exit(1)
}
