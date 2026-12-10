// Draws the app icon (1024×1024, opaque) from the design tokens: an isometric cube with
// white top, green front and red right faces on the accent violet. Reproducible:
//   swift scripts/make_app_icon.swift ios/RubikSolver/Assets.xcassets/AppIcon.appiconset/AppIcon.png
// Colours are copied from spec/tokens/tokens.json (accent, cubeBody, stickers).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

let size = 1024
let background = rgb(0x5A3FD9)
let body = rgb(0x1B1B1F)
let top = rgb(0xF4F4F2), front = rgb(0x1FA85A), right = rgb(0xD9303C)

guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { exit(1) }
context.setFillColor(background)
context.fill(CGRect(x: 0, y: 0, width: size, height: size))

// Isometric axes (y up in Core Graphics). The cube's top vertex sits above the centre.
let edge: CGFloat = 330
let centre = CGPoint(x: 512, y: 512)
let ax = CGVector(dx: cos(.pi / 6) * edge, dy: -sin(.pi / 6) * edge)    // towards the right face
let az = CGVector(dx: -cos(.pi / 6) * edge, dy: -sin(.pi / 6) * edge)   // towards the front face
let ay = CGVector(dx: 0, dy: edge)                                      // up

func point(_ p: CGPoint, _ u: CGVector, _ s: CGFloat, _ v: CGVector, _ t: CGFloat) -> CGPoint {
    CGPoint(x: p.x + u.dx * s + v.dx * t, y: p.y + u.dy * s + v.dy * t)
}

/// A face spanned by u and v from corner p: a body-coloured quad with 3×3 inset stickers.
func face(_ p: CGPoint, _ u: CGVector, _ v: CGVector, _ colour: CGColor) {
    let quad = [point(p, u, 0, v, 0), point(p, u, 1, v, 0), point(p, u, 1, v, 1), point(p, u, 0, v, 1)]
    context.setFillColor(body)
    context.addLines(between: quad)
    context.closePath()
    context.fillPath()
    let gap: CGFloat = 0.035
    let cell = (1 - gap * 4) / 3
    context.setFillColor(colour)
    for i in 0..<3 {
        for j in 0..<3 {
            let s0 = gap + CGFloat(i) * (cell + gap), t0 = gap + CGFloat(j) * (cell + gap)
            let sticker = [point(p, u, s0, v, t0), point(p, u, s0 + cell, v, t0),
                           point(p, u, s0 + cell, v, t0 + cell), point(p, u, s0, v, t0 + cell)]
            context.addLines(between: sticker)
            context.closePath()
            context.fillPath()
        }
    }
}

// The near vertical edge runs from `near` up by ay; the front face spans up-left and ay, the
// right face up-right and ay, and the top both, from the near top corner. The hexagon is
// 2·edge tall with `near` one edge below its centre.
let near = CGPoint(x: centre.x, y: centre.y - edge)
let left = CGVector(dx: -ax.dx, dy: -ax.dy)   // up-left from the near edge
let rightward = CGVector(dx: -az.dx, dy: -az.dy) // up-right from the near edge
face(near, left, ay, front)
face(near, rightward, ay, right)
face(CGPoint(x: near.x, y: near.y + edge), left, rightward, top)

guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL,
                                                        UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(destination, image, nil)
exit(CGImageDestinationFinalize(destination) ? 0 : 1)
