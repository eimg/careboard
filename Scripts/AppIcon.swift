// Run from the project root with swift Scripts/AppIcon.swift.
// Same 28 × 25 coordinate system as CareBoardMark.svg.
import CoreGraphics
import ImageIO
import Foundation

let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.setFillColor(red: 0.02, green: 0.42, blue: 0.39, alpha: 1)
c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
c.translateBy(x: 120, y: 879)
c.scaleBy(x: 28, y: -28)
c.setStrokeColor(gray: 1, alpha: 1)
c.setFillColor(gray: 1, alpha: 1)
c.setLineJoin(.round)
c.setLineWidth(1.95)
func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
c.move(to: point(9, 1.25))
c.addLine(to: point(19, 1.25))
c.addCurve(to: point(26.75, 8.85), control1: point(24.1, 1.25), control2: point(26.75, 3.95))
c.addLine(to: point(26.75, 12.65))
c.addCurve(to: point(19, 20.25), control1: point(26.75, 17.55), control2: point(24.1, 20.25))
c.addLine(to: point(12.5, 20.25))
c.addLine(to: point(7.18, 23.65))
c.addCurve(to: point(6.15, 22.97), control1: point(6.56, 24.05), control2: point(6.03, 23.7))
c.addLine(to: point(6.68, 19.98))
c.addCurve(to: point(1.25, 12.65), control1: point(3.15, 19.25), control2: point(1.25, 16.81))
c.addLine(to: point(1.25, 8.85))
c.addCurve(to: point(9, 1.25), control1: point(1.25, 3.95), control2: point(3.9, 1.25))
c.closePath()
c.strokePath()
c.setLineWidth(1.55)
c.move(to: point(6.8, 10.75))
c.addQuadCurve(to: point(14, 6.475), control: point(9.59, 6.475))
c.addQuadCurve(to: point(21.2, 10.75), control: point(18.41, 6.475))
c.addQuadCurve(to: point(14, 15.025), control: point(18.41, 15.025))
c.addQuadCurve(to: point(6.8, 10.75), control: point(9.59, 15.025))
c.closePath()
c.strokePath()
c.fillEllipse(in: CGRect(x: 11.85, y: 8.6, width: 4.3, height: 4.3))
let url = URL(fileURLWithPath: "App/Assets.xcassets/AppIcon.appiconset/CareBoard.png")
let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(destination, c.makeImage()!, nil)
precondition(CGImageDestinationFinalize(destination))
