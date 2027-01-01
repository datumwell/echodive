import AppKit

// A pair of folded wavefronts. The centre pulse fills in when capture starts.
enum Mark {
    static func draw(_ ctx: CGContext, active: Bool, color: CGColor) {
        ctx.setFillColor(color)
        ctx.setStrokeColor(color)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(1.85)
        for side in [CGFloat(-1), 1] {
            ctx.move(to: CGPoint(x: 10 + side * 8.5, y: 14.5))
            ctx.addLine(to: CGPoint(x: 10 + side * 8.5, y: 11.5))
            ctx.addLine(to: CGPoint(x: 10 + side * 3.5, y: 6.5))
            ctx.strokePath()
            ctx.move(to: CGPoint(x: 10 + side * 5, y: 16))
            ctx.addLine(to: CGPoint(x: 10 + side * 5, y: 13))
            ctx.addLine(to: CGPoint(x: 10 + side * 2, y: 10))
            ctx.strokePath()
        }
        if active {
            ctx.move(to: CGPoint(x: 10, y: 14))
            ctx.addLine(to: CGPoint(x: 10, y: 17.5))
            ctx.strokePath()
            ctx.move(to: CGPoint(x: 6.8, y: 5))
            ctx.addLine(to: CGPoint(x: 10, y: 1.8))
            ctx.addLine(to: CGPoint(x: 13.2, y: 5))
            ctx.strokePath()
        } else {
            ctx.fillEllipse(in: CGRect(x: 8.9, y: 13.4, width: 2.2, height: 2.2))
            for x in [8.5, 11.5] {
                ctx.move(to: CGPoint(x: x, y: 6.5))
                ctx.addLine(to: CGPoint(x: x, y: 2.5))
                ctx.strokePath()
            }
        }
    }

    static func statusIcon(active: Bool) -> NSImage {
        let icon = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            draw(ctx, active: active, color: NSColor.black.cgColor)
            return true
        }
        icon.isTemplate = true
        icon.accessibilityDescription = active ? "EchoDive reading" : "EchoDive paused"
        return icon
    }
}

#if ICON
@main struct RenderIcon {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        for size in [16, 32, 128, 256, 512] {
            for scale in 1...2 {
                let n = size * scale
                let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                ctx.scaleBy(x: CGFloat(n)/100, y: CGFloat(n)/100)
                let path = CGPath(roundedRect: CGRect(x: 8, y: 8, width: 84, height: 84),
                                  cornerWidth: 20, cornerHeight: 20, transform: nil)
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 3)
                ctx.addPath(path)
                ctx.fillPath()
                ctx.restoreGState()
                ctx.addPath(path)
                ctx.clip()
                let colors = [CGColor(red: 0.03, green: 0.23, blue: 0.83, alpha: 1),
                              CGColor(red: 0.03, green: 0.67, blue: 0.94, alpha: 1)]
                let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                          locations: [0,1])!
                ctx.drawLinearGradient(gradient, start: CGPoint(x: 68, y: 8), end: CGPoint(x: 34, y: 92),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                ctx.translateBy(x: 18, y: 18)
                ctx.scaleBy(x: 3.2, y: 3.2)
                Mark.draw(ctx, active: true, color: NSColor.white.cgColor)
                let bitmap = NSBitmapImageRep(cgImage: ctx.makeImage()!)
                let suffix = scale == 1 ? "" : "@2x"
                try bitmap.representation(using: .png, properties: [:])!.write(to:
                    root.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
            }
        }
    }
}
#endif
