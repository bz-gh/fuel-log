import AppKit

// App Store creative assets (product page header and search results).
// swift make_creative.swift <screenshots dir> <out.png> <header|search> [width height]
// Default size 5244 × 2950, Apple's "universal" size that works for both slots.
// Key art stays inside the centre, because the App Store crops these differently per device:
// roughly a 2.33:1 band for headers and a 3:2 band for search results.

let a = CommandLine.arguments
let dir = a[1], out = a[2], kind = a[3]
let W = CGFloat(a.count > 5 ? Double(a[4])! : 5244), H = CGFloat(a.count > 5 ? Double(a[5])! : 2950)
let search = kind == "search"

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ al: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: al) }
func image(_ name: String) -> CGImage {
    let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: "\(dir)/\(name)") as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(src, 0, nil)!
}

// Background: brand teal, deepening to the corners, with a soft glow behind the phones.
let bg = CGGradient(colorsSpace: space, colors: [rgb(0.03, 0.47, 0.44), rgb(0.01, 0.20, 0.22)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: H), end: CGPoint(x: W, y: 0), options: [])
let glowCenter = CGPoint(x: search ? W * 0.66 : W * 0.5, y: H * 0.5)
let glow = CGGradient(colorsSpace: space, colors: [rgb(0.20, 0.85, 0.72, 0.55), rgb(0.20, 0.85, 0.72, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: glowCenter, startRadius: 0, endCenter: glowCenter, endRadius: H * 0.75, options: [])

// Decoration: a big fuel-gauge arc with tick marks, faint, behind everything.
ctx.saveGState()
let gc = CGPoint(x: glowCenter.x, y: H * 0.18)
let gr = H * 0.78
ctx.setStrokeColor(rgb(1, 1, 1, 0.07)); ctx.setLineWidth(H * 0.018); ctx.setLineCap(.round)
ctx.addArc(center: gc, radius: gr, startAngle: .pi * 0.92, endAngle: .pi * 0.08, clockwise: true); ctx.strokePath()
for i in 0...10 {
    let t = CGFloat.pi * (0.92 - 0.084 * CGFloat(i))
    let r1 = gr + H * 0.04, r2 = gr + H * (i % 5 == 0 ? 0.11 : 0.075)
    ctx.move(to: CGPoint(x: gc.x + cos(t) * r1, y: gc.y + sin(t) * r1))
    ctx.addLine(to: CGPoint(x: gc.x + cos(t) * r2, y: gc.y + sin(t) * r2))
}
ctx.setLineWidth(H * 0.01); ctx.strokePath()
ctx.restoreGState()

// A phone: screenshot inside a dark bezel, rotated about its centre.
func phone(_ name: String, center: CGPoint, height h: CGFloat, angle: CGFloat, dim: CGFloat = 0) {
    let img = image(name)
    let w = h * CGFloat(img.width) / CGFloat(img.height)
    let bezel = h * 0.022
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: angle * .pi / 180)
    let outer = CGRect(x: -w / 2 - bezel, y: -h / 2 - bezel, width: w + bezel * 2, height: h + bezel * 2)
    let screen = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
    ctx.setShadow(offset: CGSize(width: 0, height: -h * 0.03), blur: h * 0.08, color: rgb(0, 0, 0, 0.45))
    ctx.addPath(CGPath(roundedRect: outer, cornerWidth: w * 0.16, cornerHeight: w * 0.16, transform: nil))
    ctx.setFillColor(rgb(0.07, 0.08, 0.09)); ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.addPath(CGPath(roundedRect: outer.insetBy(dx: bezel * 0.25, dy: bezel * 0.25), cornerWidth: w * 0.15, cornerHeight: w * 0.15, transform: nil))
    ctx.setStrokeColor(rgb(1, 1, 1, 0.12)); ctx.setLineWidth(bezel * 0.18); ctx.strokePath()
    ctx.addPath(CGPath(roundedRect: screen, cornerWidth: w * 0.13, cornerHeight: w * 0.13, transform: nil))
    ctx.clip()
    ctx.draw(img, in: screen)
    if dim > 0 { ctx.setFillColor(rgb(0, 0, 0, dim)); ctx.fill(screen) }
    ctx.restoreGState()
}

// Rounded system font, white.
func text(_ s: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, at p: CGPoint, width: CGFloat, align: NSTextAlignment) -> CGFloat {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    let font = NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: size) ?? base
    let para = NSMutableParagraphStyle(); para.alignment = align; para.lineHeightMultiple = 0.92
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white.withAlphaComponent(alpha), .paragraphStyle: para]
    let r = (s as NSString).boundingRect(with: NSSize(width: width, height: 10000), options: .usesLineFragmentOrigin, attributes: attrs)
    (s as NSString).draw(with: NSRect(x: p.x, y: p.y - r.height, width: width, height: r.height), options: .usesLineFragmentOrigin, attributes: attrs)
    return r.height
}

let ph = H * 0.70   // centre phone height: fits the 2.33:1 header band (≈ 76% of the height)
if search {
    // Search results: headline on the left, three phones on the right, all within the centre 3:2 band.
    let safeX = (W - H * 1.5) / 2
    let left = safeX + H * 0.02
    var y = H * 0.68
    y -= text("Is your dashboard honest?", size: H * 0.085, weight: .heavy, alpha: 1, at: CGPoint(x: left, y: y), width: H * 0.5, align: .left)
    y -= H * 0.035
    _ = text("Real MPG next to what your trip computer claims, for every car.", size: H * 0.036, weight: .semibold, alpha: 0.82, at: CGPoint(x: left, y: y), width: H * 0.56, align: .left)
    let cx = W * 0.66
    phone("iphone-1-garage.png", center: CGPoint(x: cx - H * 0.27, y: H * 0.47), height: ph * 0.86, angle: 8, dim: 0.08)
    phone("iphone-5-dark.png", center: CGPoint(x: cx + H * 0.27, y: H * 0.47), height: ph * 0.86, angle: -8, dim: 0.08)
    phone("iphone-2-detail.png", center: CGPoint(x: cx, y: H * 0.5), height: ph, angle: 0)
} else {
    // Header: five phones fanned across the middle, the comparison screen in front.
    let cy = H * 0.5
    phone("iphone-4-fillup.png", center: CGPoint(x: W * 0.5 - H * 0.82, y: cy - H * 0.04), height: ph * 0.78, angle: 10, dim: 0.15)
    phone("iphone-3-trends.png", center: CGPoint(x: W * 0.5 + H * 0.82, y: cy - H * 0.04), height: ph * 0.78, angle: -10, dim: 0.15)
    phone("iphone-1-garage.png", center: CGPoint(x: W * 0.5 - H * 0.43, y: cy - H * 0.01), height: ph * 0.89, angle: 5, dim: 0.06)
    phone("iphone-5-dark.png", center: CGPoint(x: W * 0.5 + H * 0.43, y: cy - H * 0.01), height: ph * 0.89, angle: -5, dim: 0.06)
    phone("iphone-2-detail.png", center: CGPoint(x: W * 0.5, y: cy), height: ph, angle: 0)
}

let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
