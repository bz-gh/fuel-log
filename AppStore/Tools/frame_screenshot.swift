import AppKit
// compose <in.png> <out.png> <width> <height> <theme: light|dark> <title> <subtitle>
let a = CommandLine.arguments
let input = NSImage(contentsOfFile: a[1])!
let W = CGFloat(Double(a[3])!), H = CGFloat(Double(a[4])!)
let dark = a[5] == "dark"
let title = a[6], subtitle = a[7]

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let full = NSRect(x: 0, y: 0, width: W, height: H)

// Background: brand teal, or near-black for dark-mode shots.
let colors = dark
    ? [NSColor(red: 0.05, green: 0.07, blue: 0.09, alpha: 1), NSColor(red: 0.02, green: 0.20, blue: 0.19, alpha: 1)]
    : [NSColor(red: 0.02, green: 0.42, blue: 0.40, alpha: 1), NSColor(red: 0.10, green: 0.70, blue: 0.60, alpha: 1)]
NSGradient(colors: colors)!.draw(in: full, angle: -70)

// Caption.
let landscape = W > H
let titleSize = landscape ? H * 0.052 : W * 0.083
let subSize = titleSize * 0.46
func font(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    return NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: size) ?? base
}
let para = NSMutableParagraphStyle(); para.alignment = .center
let topPad = landscape ? H * 0.045 : H * 0.05
let titleAttr: [NSAttributedString.Key: Any] = [.font: font(titleSize, .bold), .foregroundColor: NSColor.white, .paragraphStyle: para]
let subAttr: [NSAttributedString.Key: Any] = [.font: font(subSize, .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.82), .paragraphStyle: para]
let textWidth = W * (landscape ? 0.8 : 0.86)
let tRect = (title as NSString).boundingRect(with: NSSize(width: textWidth, height: 1000), options: .usesLineFragmentOrigin, attributes: titleAttr)
let sRect = (subtitle as NSString).boundingRect(with: NSSize(width: textWidth, height: 1000), options: .usesLineFragmentOrigin, attributes: subAttr)
let titleY = H - topPad - tRect.height
(title as NSString).draw(with: NSRect(x: (W - textWidth) / 2, y: titleY, width: textWidth, height: tRect.height), options: .usesLineFragmentOrigin, attributes: titleAttr)
let subY = titleY - subSize * 0.5 - sRect.height
(subtitle as NSString).draw(with: NSRect(x: (W - textWidth) / 2, y: subY, width: textWidth, height: sRect.height), options: .usesLineFragmentOrigin, attributes: subAttr)

// Screenshot, scaled to fit below the caption, with rounded corners and a soft shadow.
let gap = landscape ? H * 0.04 : H * 0.03
let bottomPad = landscape ? H * 0.0 : H * 0.0
let macWindow = a[1].contains("mac-")
let availH = subY - gap - bottomPad - (macWindow ? H * 0.05 : 0)
let availW = W * (landscape ? 0.9 : 0.86)
let img = input.size
// Size from real pixels, not points.
let px = NSBitmapImageRep(data: input.tiffRepresentation!)!
let iw = CGFloat(px.pixelsWide), ih = CGFloat(px.pixelsHigh)
let scale = min(availW / iw, availH / ih)
let w = iw * scale, h = ih * scale
// Phones and tablets bleed off the bottom edge slightly for a modern look; the Mac window floats.
let mac = a[1].contains("mac-")
let y = mac ? (subY - gap - h) : (subY - gap - h)
let rect = NSRect(x: (W - w) / 2, y: max(y, mac ? H * 0.04 : -h * 0.0), width: w, height: h)
let radius = mac ? w * 0.012 : w * (landscape ? 0.025 : 0.085)
let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
NSGraphicsContext.current!.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowBlurRadius = W * 0.025
shadow.shadowOffset = NSSize(width: 0, height: -W * 0.008)
shadow.set()
NSColor.black.setFill(); path.fill()
NSGraphicsContext.current!.restoreGraphicsState()
NSGraphicsContext.current!.saveGraphicsState()
path.addClip()
input.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
NSGraphicsContext.current!.restoreGraphicsState()
// Hairline edge so light screenshots separate from the background.
NSColor.white.withAlphaComponent(0.18).setStroke(); path.lineWidth = max(2, W * 0.0015); path.stroke()
_ = img

NSGraphicsContext.restoreGraphicsState()
// App Store rejects images with alpha: redraw into an opaque RGB context and write that.
let opaqueCtx = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
opaqueCtx.draw(rep.cgImage!, in: CGRect(x: 0, y: 0, width: W, height: H))
let finalImage = opaqueCtx.makeImage()!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[2]) as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, finalImage, nil)
CGImageDestinationFinalize(dest)
