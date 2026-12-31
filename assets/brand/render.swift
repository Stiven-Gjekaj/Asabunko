// Makes all the images of the logo from one vector, logo-full.svg.
// Change logo-full.svg only. Then run this script in this folder: swift render.swift
import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let catalog = root.appendingPathComponent("../../App/Resources/Assets.xcassets").standardized
let logo = try! String(contentsOf: root.appendingPathComponent("logo-full.svg"), encoding: .utf8)

/// Replaces the one part of the text that agrees with the pattern. It stops when there is not one part only.
func replace(_ pattern: String, in text: String, with new: String) -> String {
    let regex = try! NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
    let range = NSRange(text.startIndex..., in: text)
    precondition(regex.numberOfMatches(in: text, range: range) == 1, "Not one match for \(pattern)")
    return regex.stringByReplacingMatches(in: text, range: range, withTemplate: NSRegularExpression.escapedTemplate(for: new))
}

/// The logo for a light page: the word is black, and a thin black line closes the pale edges of the mark.
/// The background stays transparent. The line is on the clip, so one half of its width shows.
let light: String = {
    let outline = logo.components(separatedBy: "<clipPath id=\"squircle\">")[1].components(separatedBy: "\"")[1]
    let svg = replace("^ *#wordmark \\{.*\\n", in: logo,
                      with: "    #edge { fill: none; stroke: #000000; stroke-width: 12; }\n    #wordmark { fill: #000000; }\n")
    return replace("^  </g>\\n  <g id=\"wordmark\">", in: svg,
                   with: "    <path id=\"edge\" d=\"\(outline)\"/>\n  </g>\n  <g id=\"wordmark\">")
}()

/// The square of the app icon: the mark fills the width, so that no bar shows at the sides.
/// The word and a few rows of the mark at the top and the bottom are outside. The mark has no round
/// clip here, because iOS rounds the corners itself, and two shapes leave a thin black edge.
let icon = replace(" clip-path=\"url\\(#squircle\\)\"",
                   in: replace("viewBox=\"[^\"]*\"", in: logo, with: "viewBox=\"319 183.5 599 599\""), with: "")

/// Writes the vector as a square PNG. An opaque PNG has a black background and no alpha channel,
/// because iOS does not take an app icon that has one.
func write(_ svg: String, _ size: Int, opaque: Bool, to path: URL) {
    let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue)!
    let square = CGRect(x: 0, y: 0, width: size, height: size)
    if opaque {
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(square)
    }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSImage(data: Data(svg.utf8))!.draw(in: square)
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: path)
}

try! light.write(to: root.appendingPathComponent("logo-full-light.svg"), atomically: true, encoding: .utf8)
write(logo, 1254, opaque: false, to: root.appendingPathComponent("logo-full.png"))
write(light, 1254, opaque: false, to: root.appendingPathComponent("logo-full-light.png"))
write(icon, 512, opaque: true, to: root.appendingPathComponent("icon-512.png"))
write(icon, 1024, opaque: true, to: catalog.appendingPathComponent("AppIcon.appiconset/icon-1024.png"))
write(icon, 600, opaque: true, to: catalog.appendingPathComponent("Mark.imageset/mark.png"))
