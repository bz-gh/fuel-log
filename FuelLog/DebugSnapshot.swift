#if DEBUG && os(macOS)
import AppKit
import SwiftUI

/// Debug-only: Debug › Save Window Snapshot writes the front window, title bar included, as a
/// Retina PNG into $FUELLOG_SNAPSHOT_DIR. Used to make App Store screenshots.
struct DebugCommands: Commands {
    var body: some Commands {
        CommandMenu("Debug") {
            Button("Save Window Snapshot") { Self.snapshot() }
                .keyboardShortcut("s", modifiers: [.command, .option, .control])
        }
    }

    @MainActor static func snapshot() {
        guard let dir = ProcessInfo.processInfo.environment["FUELLOG_SNAPSHOT_DIR"],
              let window = NSApp.windows.first(where: { $0.isVisible && $0.title != "Settings" && $0.isMainWindow })
                ?? NSApp.windows.first(where: { $0.isVisible }),
              let frameView = window.contentView?.superview else { return }
        // Render the layer tree: unlike cacheDisplay, this includes the sidebar, whose
        // translucent material view otherwise draws nothing into a snapshot.
        let bounds = frameView.bounds
        let scale = window.backingScaleFactor
        // FUELLOG_SNAPSHOT_MODE=cache draws through AppKit instead, which includes table views
        // (the sidebar list) that the layer render leaves blank.
        if ProcessInfo.processInfo.environment["FUELLOG_SNAPSHOT_MODE"] == "cache",
           let rep = frameView.bitmapImageRepForCachingDisplay(in: bounds) {
            frameView.cacheDisplay(in: bounds, to: rep)
            let name = "mac-\(Int(Date().timeIntervalSince1970)).png"
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appending(path: name))
            return
        }
        guard let layer = frameView.layer,
              let ctx = CGContext(data: nil, width: Int(bounds.width * scale), height: Int(bounds.height * scale),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        if !frameView.isFlipped {
            // CALayer.render draws top-down; flip for a non-flipped AppKit frame view.
        }
        layer.render(in: ctx)
        guard let image = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        let name = "mac-\(Int(Date().timeIntervalSince1970)).png"
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appending(path: name))
    }
}
#endif
