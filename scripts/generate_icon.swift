import AppKit
import CoreGraphics
import ImageIO

let sizes: [(points: Int, scale: Int)] = [
    (16, 1),
    (16, 2),
    (32, 1),
    (32, 2),
    (128, 1),
    (128, 2),
    (256, 1),
    (256, 2),
    (512, 1),
    (512, 2)
]

func renderIconRep(points: Int, scale: Int) -> NSBitmapImageRep? {
    let size = points * scale
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: points, height: points)

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225

    // Drop shadow
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -s * 0.025), blur: s * 0.05, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    let bgPath = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    cg.addPath(bgPath)
    cg.setFillColor(NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.15, alpha: 1.0).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle for gradient background
    cg.saveGState()
    cg.addPath(bgPath)
    cg.clip()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.26, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.13, alpha: 1.0).cgColor
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
    }

    // Subtle glowing border
    cg.addPath(bgPath)
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor)
    cg.setLineWidth(max(1.0, s * 0.015))
    cg.strokePath()

    // Viewfinder corner brackets
    let bracketInset = rect.width * 0.18
    let bRect = rect.insetBy(dx: bracketInset, dy: bracketInset)
    let bLen = bRect.width * 0.20
    let bThick = max(1.5, s * 0.028)
    cg.setStrokeColor(NSColor(calibratedRed: 0.25, green: 0.85, blue: 0.98, alpha: 0.9).cgColor)
    cg.setLineWidth(bThick)
    cg.setLineCap(.round)

    // Top-left bracket
    cg.move(to: CGPoint(x: bRect.minX, y: bRect.maxY - bLen))
    cg.addLine(to: CGPoint(x: bRect.minX, y: bRect.maxY))
    cg.addLine(to: CGPoint(x: bRect.minX + bLen, y: bRect.maxY))
    // Top-right bracket
    cg.move(to: CGPoint(x: bRect.maxX - bLen, y: bRect.maxY))
    cg.addLine(to: CGPoint(x: bRect.maxX, y: bRect.maxY))
    cg.addLine(to: CGPoint(x: bRect.maxX, y: bRect.maxY - bLen))
    // Bottom-left bracket
    cg.move(to: CGPoint(x: bRect.minX, y: bRect.minY + bLen))
    cg.addLine(to: CGPoint(x: bRect.minX, y: bRect.minY))
    cg.addLine(to: CGPoint(x: bRect.minX + bLen, y: bRect.minY))
    // Bottom-right bracket
    cg.move(to: CGPoint(x: bRect.maxX - bLen, y: bRect.minY))
    cg.addLine(to: CGPoint(x: bRect.maxX, y: bRect.minY))
    cg.addLine(to: CGPoint(x: bRect.maxX, y: bRect.minY + bLen))
    cg.strokePath()

    // Outer metallic ring around record button
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let outerRadius = rect.width * 0.25
    let outerRingRect = CGRect(x: center.x - outerRadius, y: center.y - outerRadius, width: outerRadius * 2, height: outerRadius * 2)
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.88).cgColor)
    cg.setLineWidth(max(1.5, s * 0.032))
    cg.strokeEllipse(in: outerRingRect)

    // Glowing Crimson Record Circle
    let innerRadius = rect.width * 0.18
    let innerRect = CGRect(x: center.x - innerRadius, y: center.y - innerRadius, width: innerRadius * 2, height: innerRadius * 2)
    let recColors = [
        NSColor(calibratedRed: 1.0, green: 0.30, blue: 0.35, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.85, green: 0.06, blue: 0.18, alpha: 1.0).cgColor
    ] as CFArray
    cg.saveGState()
    cg.setShadow(offset: .zero, blur: s * 0.04, color: NSColor(calibratedRed: 1.0, green: 0.15, blue: 0.25, alpha: 0.75).cgColor)
    cg.addEllipse(in: innerRect)
    cg.clip()
    if let recGrad = CGGradient(colorsSpace: colorSpace, colors: recColors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            recGrad,
            start: CGPoint(x: innerRect.midX, y: innerRect.maxY),
            end: CGPoint(x: innerRect.midX, y: innerRect.minY),
            options: []
        )
    }
    cg.restoreGState()

    // White play triangle inside record circle for YouTube / Video capture look
    if size >= 32 {
        let triRadius = innerRadius * 0.42
        let triPath = CGMutablePath()
        let xOffset = triRadius * 0.15
        triPath.move(to: CGPoint(x: center.x - triRadius * 0.65 + xOffset, y: center.y + triRadius * 0.85))
        triPath.addLine(to: CGPoint(x: center.x - triRadius * 0.65 + xOffset, y: center.y - triRadius * 0.85))
        triPath.addLine(to: CGPoint(x: center.x + triRadius * 0.95 + xOffset, y: center.y))
        triPath.closeSubpath()
        cg.addPath(triPath)
        cg.setFillColor(NSColor.white.withAlphaComponent(0.95).cgColor)
        cg.fillPath()
    }

    // "4K" pill badge at bottom
    if size >= 64 {
        let badgeW = rect.width * 0.28
        let badgeH = rect.height * 0.13
        let badgeRect = CGRect(x: center.x - badgeW / 2, y: rect.minY + rect.height * 0.08, width: badgeW, height: badgeH)
        let badgePath = CGPath(roundedRect: badgeRect, cornerWidth: badgeH * 0.4, cornerHeight: badgeH * 0.4, transform: nil)
        cg.addPath(badgePath)
        cg.setFillColor(NSColor(calibratedRed: 0.05, green: 0.72, blue: 0.90, alpha: 0.95).cgColor)
        cg.fillPath()

        let font = NSFont.systemFont(ofSize: badgeH * 0.68, weight: .heavy)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black
        ]
        let str = NSAttributedString(string: "4K", attributes: attrs)
        let strSize = str.size()
        str.draw(at: CGPoint(x: badgeRect.midX - strSize.width / 2, y: badgeRect.midY - strSize.height / 2))
    }

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    return rep
}

let icnsURL = URL(fileURLWithPath: "AppIcon.icns")
guard let dest = CGImageDestinationCreateWithURL(icnsURL as CFURL, "com.apple.icns" as CFString, sizes.count, nil) else {
    fatalError("Failed to create CGImageDestination for icns")
}

for item in sizes {
    if let rep = renderIconRep(points: item.points, scale: item.scale),
       let cgImg = rep.cgImage {
        let dpi = CGFloat(72 * item.scale)
        let props: [CFString: Any] = [
            kCGImagePropertyDPIWidth: dpi,
            kCGImagePropertyDPIHeight: dpi
        ]
        CGImageDestinationAddImage(dest, cgImg, props as CFDictionary)
    }
}

guard CGImageDestinationFinalize(dest) else {
    fatalError("Failed to finalize AppIcon.icns")
}
print("Generated AppIcon.icns successfully.")
