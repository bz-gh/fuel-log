import AppKit
// Clearly fake sample cards for screenshots: swift make_sample_cards.swift <out dir>
// Writes license-front.jpg, license-back.jpg, insurance-front.jpg (ID-1 card shape, 1012 × 638).
let out = CommandLine.arguments[1]
let W: CGFloat = 1012, H: CGFloat = 638

func card(_ name: String, _ draw: () -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])!.write(to: URL(fileURLWithPath: "\(out)/\(name)"))
}
func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight = .regular, _ color: NSColor = .black) {
    (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
}
func label(_ k: String, _ v: String, _ x: CGFloat, _ y: CGFloat) {
    text(k, x, y + 30, 18, .semibold, NSColor(white: 0.45, alpha: 1)); text(v, x, y, 30, .semibold)
}
func person(_ rect: NSRect) {
    NSColor(calibratedRed: 0.80, green: 0.86, blue: 0.90, alpha: 1).setFill(); NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14).fill()
    NSColor(calibratedRed: 0.55, green: 0.63, blue: 0.70, alpha: 1).setFill()
    let r = rect.width * 0.22
    NSBezierPath(ovalIn: NSRect(x: rect.midX - r, y: rect.maxY - rect.height * 0.30 - r, width: r * 2, height: r * 2)).fill()
    NSBezierPath(roundedRect: NSRect(x: rect.minX + rect.width * 0.14, y: rect.minY, width: rect.width * 0.72, height: rect.height * 0.42),
                 xRadius: rect.width * 0.3, yRadius: rect.width * 0.3).fill()
}
func sample() {
    let s = "SAMPLE" as NSString
    s.draw(at: NSPoint(x: W - 300, y: 40), withAttributes: [.font: NSFont.systemFont(ofSize: 58, weight: .heavy), .foregroundColor: NSColor.systemRed.withAlphaComponent(0.35)])
}

card("license-front.jpg") {
    NSGradient(colors: [NSColor(calibratedRed: 0.93, green: 0.96, blue: 1, alpha: 1), NSColor(calibratedRed: 0.82, green: 0.90, blue: 0.98, alpha: 1)])!.draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: -30)
    NSColor(calibratedRed: 0.10, green: 0.32, blue: 0.62, alpha: 1).setFill(); NSRect(x: 0, y: H - 110, width: W, height: 110).fill()
    text("DRIVER LICENSE", 40, H - 78, 46, .heavy, .white)
    text("SAMPLE STATE", W - 300, H - 70, 28, .bold, NSColor.white.withAlphaComponent(0.8))
    person(NSRect(x: 40, y: 70, width: 250, height: 320))
    label("DL", "S123 4567 8901", 330, 400)
    label("CLASS", "D", 330, 320); label("EXP", "12/25/2026", 520, 320)
    label("DOB", "04/12/1988", 330, 240); label("ISS", "01/02/2023", 520, 240)
    label("NAME", "JORDAN TAYLOR", 330, 160)
    sample()
}
card("license-back.jpg") {
    NSColor(white: 0.97, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    NSColor.black.setFill()
    var x: CGFloat = 60
    var seed: UInt32 = 7
    while x < W - 60 { seed = seed &* 1103515245 &+ 12345; let w = CGFloat(2 + Int(seed >> 16) % 7); NSRect(x: x, y: 330, width: w, height: 190).fill(); x += w + 4 }
    text("RESTRICTIONS: CORRECTIVE LENSES", 60, 230, 30, .semibold)
    text("ENDORSEMENTS: NONE", 60, 180, 30, .semibold)
    sample()
}
card("insurance-front.jpg") {
    NSColor.white.setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    NSColor(calibratedRed: 0.05, green: 0.55, blue: 0.45, alpha: 1).setFill(); NSRect(x: 0, y: H - 120, width: W, height: 120).fill()
    text("COASTLINE MUTUAL", 40, H - 72, 40, .heavy, .white)
    text("Auto Insurance ID Card", 40, H - 108, 24, .medium, NSColor.white.withAlphaComponent(0.85))
    label("POLICY", "CM-4471-0921", 40, 380); label("EFFECTIVE", "06/01/2026", 420, 380); label("EXPIRES", "06/01/2027", 700, 380)
    label("VEHICLE", "2025 TOYOTA RAV4 HYBRID", 40, 280)
    label("INSURED", "JORDAN TAYLOR", 40, 180)
    sample()
}
