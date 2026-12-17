// Renders the OSM-XR app icons. Run from the repo root: swift tools/make_icons.swift
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 0xff) / 255, CGFloat((hex >> 8) & 0xff) / 255, CGFloat(hex & 0xff) / 255, a])!
}

func gradient(_ colors: [CGColor], _ locs: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locs)!
}

/// Draws the artwork into a square of side `s` whose origin is the bottom-left corner (CoreGraphics y-up).
func drawArtwork(_ c: CGContext, _ s: CGFloat, cast: Bool) {
    // Background: deep navy with a teal glow from the top.
    c.drawLinearGradient(gradient([rgb(0x0B2740), rgb(0x05070C)], [0, 1]), start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])
    c.drawRadialGradient(gradient([rgb(0x5EE0FF, 0.38), rgb(0x5EE0FF, 0)], [0, 1]),
                         startCenter: CGPoint(x: s * 0.5, y: s * 0.52), startRadius: 0,
                         endCenter: CGPoint(x: s * 0.5, y: s * 0.52), endRadius: s * 0.55, options: [])

    // Orbit ring behind the visor.
    c.saveGState()
    c.translateBy(x: s * 0.5, y: s * 0.5)
    c.rotate(by: -0.32)
    c.setStrokeColor(rgb(0x5EE0FF, 0.85))
    c.setLineWidth(s * 0.022)
    c.strokeEllipse(in: CGRect(x: -s * 0.42, y: -s * 0.16, width: s * 0.84, height: s * 0.32))
    c.restoreGState()

    // Visor body.
    let vw = s * 0.66, vh = s * 0.30
    let visor = CGRect(x: (s - vw) / 2, y: s * 0.5 - vh / 2, width: vw, height: vh)
    let body = CGPath(roundedRect: visor, cornerWidth: vh * 0.46, cornerHeight: vh * 0.46, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.05, color: rgb(0x000000, 0.55))
    c.addPath(body); c.setFillColor(rgb(0xF4F7FF)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(body); c.clip()
    c.drawLinearGradient(gradient([rgb(0xFFFFFF), rgb(0xC9D3E6)], [0, 1]), start: CGPoint(x: 0, y: visor.maxY), end: CGPoint(x: 0, y: visor.minY), options: [])
    c.restoreGState()

    // Lenses with a cyan glow, separated by a nose bridge.
    let lw = vw * 0.36, lh = vh * 0.58, gap = vw * 0.08
    for i in 0..<2 {
        let x = s * 0.5 + (i == 0 ? -gap / 2 - lw : gap / 2)
        let r = CGRect(x: x, y: s * 0.5 - lh / 2 + vh * 0.02, width: lw, height: lh)
        let lens = CGPath(roundedRect: r, cornerWidth: lh * 0.42, cornerHeight: lh * 0.42, transform: nil)
        c.saveGState()
        c.addPath(lens); c.clip()
        c.drawLinearGradient(gradient([rgb(0x8AF0FF), rgb(0x1C8FD6), rgb(0x0B3A66)], [0, 0.55, 1]),
                             start: CGPoint(x: r.minX, y: r.maxY), end: CGPoint(x: r.maxX, y: r.minY), options: [])
        // Glint.
        c.setFillColor(rgb(0xFFFFFF, 0.55))
        c.fillEllipse(in: CGRect(x: r.minX + lw * 0.14, y: r.maxY - lh * 0.42, width: lw * 0.22, height: lh * 0.22))
        c.restoreGState()
    }
    let nose = CGMutablePath()
    nose.move(to: CGPoint(x: s * 0.5 - vw * 0.07, y: visor.minY - 1))
    nose.addQuadCurve(to: CGPoint(x: s * 0.5 + vw * 0.07, y: visor.minY - 1), control: CGPoint(x: s * 0.5, y: visor.minY + vh * 0.42))
    nose.closeSubpath()
    c.addPath(nose); c.setFillColor(rgb(0x0A1A2C)); c.fillPath()

    // Orbit ring passing in front of the visor on the lower-right.
    c.saveGState()
    c.translateBy(x: s * 0.5, y: s * 0.5)
    c.rotate(by: -0.32)
    c.addRect(CGRect(x: 0, y: -s, width: s, height: s))
    c.clip()
    c.setStrokeColor(rgb(0x5EE0FF))
    c.setLineWidth(s * 0.022)
    c.strokeEllipse(in: CGRect(x: -s * 0.42, y: -s * 0.16, width: s * 0.84, height: s * 0.32))
    c.restoreGState()

    // Little planet riding the orbit.
    c.setFillColor(rgb(0xFFD23F))
    c.fillEllipse(in: CGRect(x: s * 0.79, y: s * 0.40, width: s * 0.07, height: s * 0.07))

    if cast {
        // Cast waves in the top-right corner.
        c.setStrokeColor(rgb(0x5EE0FF))
        c.setLineCap(.round)
        c.setLineWidth(s * 0.03)
        let o = CGPoint(x: s * 0.74, y: s * 0.74)
        c.setFillColor(rgb(0x5EE0FF))
        c.fillEllipse(in: CGRect(x: o.x - s * 0.025, y: o.y - s * 0.025, width: s * 0.05, height: s * 0.05))
        for k in 1...2 {
            c.addArc(center: o, radius: s * (0.06 + 0.055 * CGFloat(k)), startAngle: 0.1, endAngle: .pi / 2 - 0.1, clockwise: false)
            c.strokePath()
        }
    }
}

func render(size: Int, mac: Bool) -> CGImage {
    let s = CGFloat(size)
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    if mac {
        // macOS icon grid: 824/1024 rounded square with a soft shadow.
        let inset = s * 100 / 1024, side = s * 824 / 1024
        let rect = CGRect(x: inset, y: inset + s * 0.01, width: side, height: side)
        let shape = CGPath(roundedRect: rect, cornerWidth: side * 0.225, cornerHeight: side * 0.225, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -s * 0.012), blur: s * 0.03, color: rgb(0x000000, 0.45))
        c.addPath(shape); c.setFillColor(rgb(0x05070C)); c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(shape); c.clip()
        c.translateBy(x: rect.minX, y: rect.minY)
        drawArtwork(c, side, cast: true)
        c.restoreGState()
    } else {
        drawArtwork(c, s, cast: false)
    }
    return c.makeImage()!
}

func write(_ img: CGImage, _ path: String, opaque: Bool) {
    var image = img
    if opaque {
        // The App Store rejects iPhone icons with an alpha channel.
        let c = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        image = c.makeImage()!
    }
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

let iosSet = "ios/OmniXR/Assets.xcassets/AppIcon.appiconset"
write(render(size: 1024, mac: false), "\(iosSet)/icon-1024.png", opaque: true)
try! """
{"images":[{"filename":"icon-1024.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}
""".write(toFile: "\(iosSet)/Contents.json", atomically: true, encoding: .utf8)

let macSet = "mac/OmniXRCast/Assets.xcassets/AppIcon.appiconset"
var entries: [String] = []
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let name = "icon-\(base)@\(scale)x.png"
        write(render(size: px, mac: true), "\(macSet)/\(name)", opaque: false)
        entries.append(#"{"filename":"\#(name)","idiom":"mac","scale":"\#(scale)x","size":"\#(base)x\#(base)"}"#)
    }
}
try! #"{"images":[\#(entries.joined(separator: ","))],"info":{"author":"xcode","version":1}}"#
    .write(toFile: "\(macSet)/Contents.json", atomically: true, encoding: .utf8)

for dir in ["ios/OmniXR/Assets.xcassets", "mac/OmniXRCast/Assets.xcassets"] {
    try! #"{"info":{"author":"xcode","version":1}}"#.write(toFile: "\(dir)/Contents.json", atomically: true, encoding: .utf8)
}
write(render(size: 1024, mac: true), "tools/preview-mac-icon.png", opaque: false)
print("Icons written")
