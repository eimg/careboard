// Run from the project root with swift Scripts/AppIcon.swift on macOS.
// The four paths share the 100 × 100 design coordinates of CareBoardMark.svg.
import CoreGraphics
import ImageIO
import Foundation

let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.translateBy(x: 0, y: 1024)
c.scaleBy(x: 10.24, y: -10.24)

func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

// The Home Screen gets a more saturated Iris. Keep the in-app mark monochrome.
let iris = CGGradient(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                      colorComponents: [
                        134 / 255, 121 / 255, 237 / 255, 1,
                        98 / 255, 86 / 255, 198 / 255, 1,
                        70 / 255, 58 / 255, 149 / 255, 1
                      ], locations: [0, 0.55, 1], count: 3)!
c.drawLinearGradient(iris, start: point(30, 0), end: point(70, 100),
                     options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

// Reflect the top-left tile across the board's centre at (50, 47).
func drawTile(mirrorX: Bool, mirrorY: Bool) {
    c.saveGState()
    c.translateBy(x: mirrorX ? 100 : 0, y: mirrorY ? 94 : 0)
    c.scaleBy(x: mirrorX ? -1 : 1, y: mirrorY ? -1 : 1)
    c.move(to: point(16, 36))
    c.addCurve(to: point(36, 16), control1: point(16, 22), control2: point(22.5, 16))
    c.addLine(to: point(44.5, 16))
    c.addQuadCurve(to: point(47.5, 19), control: point(47.5, 16))
    c.addLine(to: point(47.5, 41.5))
    c.addQuadCurve(to: point(44.5, 44.5), control: point(47.5, 44.5))
    c.addLine(to: point(19, 44.5))
    c.addQuadCurve(to: point(16, 41.5), control: point(16, 44.5))
    c.closePath()
    c.fillPath()
    c.restoreGState()
}

c.setFillColor(gray: 1, alpha: 1)
drawTile(mirrorX: false, mirrorY: false)
drawTile(mirrorX: true, mirrorY: false)
drawTile(mirrorX: true, mirrorY: true)

// The amber tile forms the tail of the speech bubble.
c.setFillColor(red: 1, green: 206 / 255, blue: 128 / 255, alpha: 1)
c.move(to: point(16, 52.5))
c.addQuadCurve(to: point(19, 49.5), control: point(16, 49.5))
c.addLine(to: point(44.5, 49.5))
c.addQuadCurve(to: point(47.5, 52.5), control: point(47.5, 49.5))
c.addLine(to: point(47.5, 75))
c.addQuadCurve(to: point(44.5, 78), control: point(47.5, 78))
c.addLine(to: point(41, 78))
c.addLine(to: point(26.5, 87))
c.addCurve(to: point(23.4, 85), control1: point(24.6, 88.2), control2: point(23, 87.2))
c.addLine(to: point(25, 75.8))
c.addQuadCurve(to: point(16, 58), control: point(16, 72))
c.closePath()
c.fillPath()

let url = URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset/CareBoard.png")
let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(destination, c.makeImage()!, nil)
precondition(CGImageDestinationFinalize(destination))
