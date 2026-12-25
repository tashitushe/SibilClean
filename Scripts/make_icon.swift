import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Original SibilClean artwork, matching the Soft Light dashboard. No network or third-party assets.
let size = 1024
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                    bytesPerRow: size * 4, space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
let square = CGPath(roundedRect: CGRect(x: 76, y: 76, width: 872, height: 872), cornerWidth: 216, cornerHeight: 216, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -19), blur: 40, color: color(0x102667, 0.30))
ctx.setFillColor(color(0x3474F5)); ctx.addPath(square); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState(); ctx.addPath(square); ctx.clip()
let gradient = CGGradient(colorsSpace: colorSpace, colors: [color(0x75A9FF), color(0x3D7FF8), color(0x2149D7)] as CFArray,
                          locations: [0, 0.45, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 48, y: 1000), end: CGPoint(x: 976, y: 24), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
let sheen = CGGradient(colorsSpace: colorSpace, colors: [color(0xFFFFFF, 0.15), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sheen, start: CGPoint(x: 0, y: 950), end: CGPoint(x: 700, y: 400), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
ctx.restoreGState()
ctx.setStrokeColor(color(0xFFFFFF, 0.22)); ctx.setLineWidth(4); ctx.addPath(square); ctx.strokePath()
// Smooth four-point sparkle silhouette: one bold mark stays legible at 16 px.
let star = CGMutablePath()
star.move(to: CGPoint(x: 512, y: 781))
star.addCurve(to: CGPoint(x: 771, y: 512), control1: CGPoint(x: 550, y: 626), control2: CGPoint(x: 619, y: 550))
star.addCurve(to: CGPoint(x: 512, y: 243), control1: CGPoint(x: 618, y: 474), control2: CGPoint(x: 550, y: 397))
star.addCurve(to: CGPoint(x: 253, y: 512), control1: CGPoint(x: 474, y: 397), control2: CGPoint(x: 406, y: 474))
star.addCurve(to: CGPoint(x: 512, y: 781), control1: CGPoint(x: 405, y: 550), control2: CGPoint(x: 474, y: 626))
star.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 24, color: color(0x153782, 0.25))
ctx.setFillColor(color(0xFFFFFF)); ctx.addPath(star); ctx.fillPath(); ctx.restoreGState()
ctx.saveGState(); ctx.addPath(star); ctx.clip()
let starGradient = CGGradient(colorsSpace: colorSpace, colors: [color(0xFFFFFF), color(0xE2ECFF)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(starGradient, start: CGPoint(x: 512, y: 780), end: CGPoint(x: 512, y: 240), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]); ctx.restoreGState()
let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/icon-source/AppIcon-1024.png")
let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, ctx.makeImage()!, nil)
precondition(CGImageDestinationFinalize(destination))
