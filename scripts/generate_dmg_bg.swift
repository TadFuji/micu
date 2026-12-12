// SPDX-License-Identifier: MIT
import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: swift scripts/generate_dmg_bg.swift <output-png-path>\n", stderr)
    Foundation.exit(2)
}

let outputPath = CommandLine.arguments[1]
let logicalWidth: CGFloat = 600
let logicalHeight: CGFloat = 380
let scale: CGFloat = 2
let pixelWidth = Int(logicalWidth * scale)
let pixelHeight = Int(logicalHeight * scale)

func srgbColor(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1.0) -> CGColor {
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    return CGColor(colorSpace: space, components: [red / 255.0, green / 255.0, blue / 255.0, alpha])!
}

func nsColor(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1.0) -> NSColor {
    NSColor(srgbRed: red / 255.0, green: green / 255.0, blue: blue / 255.0, alpha: alpha)
}

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: pixelWidth,
    pixelsHigh: pixelHeight,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Error: Failed to allocate bitmap image rep.\n", stderr)
    Foundation.exit(1)
}

// Logical 600x380 pt at 144 DPI (2x Retina) so Finder renders it crisp without scaling up.
rep.size = NSSize(width: logicalWidth, height: logicalHeight)

guard let nsContext = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("Error: Failed to create graphics context.\n", stderr)
    Foundation.exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = nsContext
defer { NSGraphicsContext.restoreGraphicsState() }

let cg = nsContext.cgContext
cg.setAllowsAntialiasing(true)
cg.setShouldAntialias(true)
cg.interpolationQuality = .high
cg.scaleBy(x: scale, y: scale)

let canvasRect = CGRect(x: 0, y: 0, width: logicalWidth, height: logicalHeight)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

// 1. Deep navy-slate background gradient matching assets/micu-banner.svg
let bgGradient = CGGradient(
    colorsSpace: colorSpace,
    colors: [
        srgbColor(11, 18, 32),
        srgbColor(17, 28, 51),
        srgbColor(13, 25, 43)
    ] as CFArray,
    locations: [0.0, 0.55, 1.0]
)!
cg.drawLinearGradient(
    bgGradient,
    start: CGPoint(x: 0, y: logicalHeight),
    end: CGPoint(x: logicalWidth, y: 0),
    options: []
)

// 2. Subtle blue & indigo atmospheric glows
let blueGlow = CGGradient(
    colorsSpace: colorSpace,
    colors: [srgbColor(56, 189, 248, 0.16), srgbColor(56, 189, 248, 0.0)] as CFArray,
    locations: [0.0, 1.0]
)!
cg.drawRadialGradient(
    blueGlow,
    startCenter: CGPoint(x: 165, y: 185),
    startRadius: 10,
    endCenter: CGPoint(x: 165, y: 185),
    endRadius: 210,
    options: []
)

let indigoGlow = CGGradient(
    colorsSpace: colorSpace,
    colors: [srgbColor(129, 140, 248, 0.14), srgbColor(129, 140, 248, 0.0)] as CFArray,
    locations: [0.0, 1.0]
)!
cg.drawRadialGradient(
    indigoGlow,
    startCenter: CGPoint(x: 435, y: 185),
    startRadius: 10,
    endCenter: CGPoint(x: 435, y: 185),
    endRadius: 210,
    options: []
)

// 3. Drop-zone frames aligned to Finder icon coordinates {165, 195} & {435, 195}
// Finder y_top=195 -> CG y = 380 - 195 = 185
for centerX in [165.0, 435.0] {
    let box = CGRect(x: centerX - 66, y: 185 - 66, width: 132, height: 132)
    let path = CGPath(roundedRect: box, cornerWidth: 26, cornerHeight: 26, transform: nil)
    cg.saveGState()
    cg.addPath(path)
    cg.setFillColor(srgbColor(15, 23, 42, 0.42))
    cg.fillPath()
    cg.addPath(path)
    cg.setStrokeColor(srgbColor(148, 163, 184, 0.22))
    cg.setLineWidth(1.2)
    cg.strokePath()
    cg.restoreGState()
}

// 4. Central arrow between micu.app (x=165) and Applications (x=435)
cg.saveGState()
let arrowY: CGFloat = 185
let arrowPath = CGMutablePath()
arrowPath.move(to: CGPoint(x: 258, y: arrowY))
arrowPath.addLine(to: CGPoint(x: 336, y: arrowY))
arrowPath.move(to: CGPoint(x: 320, y: arrowY + 13))
arrowPath.addLine(to: CGPoint(x: 338, y: arrowY))
arrowPath.addLine(to: CGPoint(x: 320, y: arrowY - 13))

cg.setShadow(offset: .zero, blur: 10, color: srgbColor(56, 189, 248, 0.55))
cg.addPath(arrowPath)
cg.setStrokeColor(srgbColor(56, 189, 248, 0.92))
cg.setLineWidth(3.2)
cg.setLineCap(.round)
cg.setLineJoin(.round)
cg.strokePath()
cg.restoreGState()

// 5. Typography: title & drag instructions
let titleParagraph = NSMutableParagraphStyle()
titleParagraph.alignment = .center

let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 22, weight: .bold),
    .foregroundColor: nsColor(248, 250, 252, 0.96),
    .paragraphStyle: titleParagraph
]
let subtitleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
    .foregroundColor: nsColor(203, 213, 225, 0.90),
    .paragraphStyle: titleParagraph
]
let footerAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 10.5, weight: .regular),
    .foregroundColor: nsColor(148, 163, 184, 0.85),
    .paragraphStyle: titleParagraph
]

NSAttributedString(string: "micu", attributes: titleAttrs)
    .draw(in: CGRect(x: 0, y: logicalHeight - 52, width: logicalWidth, height: 30))

NSAttributedString(string: "Drag micu to Applications  ·  micu を Applications へドラッグ", attributes: subtitleAttrs)
    .draw(in: CGRect(x: 0, y: logicalHeight - 76, width: logicalWidth, height: 22))

NSAttributedString(string: "Push-to-Talk Voice Dictation & English Mode for macOS", attributes: footerAttrs)
    .draw(in: CGRect(x: 0, y: 20, width: logicalWidth, height: 18))

// Subtle outer inset border
let borderPath = CGPath(
    roundedRect: canvasRect.insetBy(dx: 0.5, dy: 0.5),
    cornerWidth: 0,
    cornerHeight: 0,
    transform: nil
)
cg.addPath(borderPath)
cg.setStrokeColor(srgbColor(56, 189, 248, 0.14))
cg.setLineWidth(1)
cg.strokePath()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Error: Failed to encode PNG data.\n", stderr)
    Foundation.exit(1)
}

let outURL = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try pngData.write(to: outURL, options: .atomic)
print("Generated DMG background at \(outURL.path) (\(pixelWidth)x\(pixelHeight)px)")
