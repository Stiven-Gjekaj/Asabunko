// Makes the banner for a light page: the full logo on a black card with round corners.
import AppKit
let src = NSImage(contentsOfFile: "logo-full.png")!
var rect = CGRect(origin: .zero, size: src.size)
let logo = src.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
let side = CGFloat(logo.width)
let ctx = CGContext(data: nil, width: logo.width, height: logo.height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let square = CGRect(x: 0, y: 0, width: side, height: CGFloat(logo.height))
ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
ctx.addPath(CGPath(roundedRect: square, cornerWidth: side * 0.12, cornerHeight: side * 0.12, transform: nil))
ctx.fillPath()
ctx.draw(logo, in: square)
try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "logo-full-light.png"))
