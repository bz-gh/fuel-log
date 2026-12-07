import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import FuelLogCore
#if os(iOS)
import AVFoundation
import VisionKit
#endif

/// Buttons that fill a fill-up from the pump display or a receipt. Everything is read on the
/// device by the system's own text recognition; nothing is sent anywhere.
struct ScanButtons: View {
    let tint: Color
    let onRead: (PumpReading) -> Void
    @State private var showingLive = false
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var photoItem: PhotosPickerItem?
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        HStack(spacing: 10) {
            #if os(iOS)
            if LivePumpScanner.isSupported {
                Button { Task { await openLiveScanner() } } label: {
                    Label("Scan Pump", systemImage: "camera.viewfinder").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            #endif
            Menu {
                Button("Photo Library…", systemImage: "photo.on.rectangle") { showingPhotos = true }
                Button("Choose File…", systemImage: "folder") { showingFiles = true }
            } label: {
                Label(working ? "Reading…" : "From Photo", systemImage: working ? "hourglass" : "doc.text.viewfinder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(working)
        }
        .controlSize(.large)
        .tint(tint)
        .photosPicker(isPresented: $showingPhotos, selection: $photoItem, matching: .images)
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image]) { result in
            guard let url = try? result.get() else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) { read(data) }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { read(data) }
                photoItem = nil
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showingLive) {
            LiveScanSheet { reading in
                showingLive = false
                onRead(reading)
            }
        }
        #endif
        .alert("Couldn't Read the Numbers", isPresented: .constant(problem != nil), presenting: problem) { _ in
            Button("OK") { problem = nil }
        } message: { Text($0) }
    }

    private func read(_ data: Data) {
        working = true
        Task {
            defer { working = false }
            do {
                let reading = try await PumpScanner.read(imageData: data)
                if reading.verified {
                    onRead(reading)
                } else {
                    problem = "Fuel Log only fills in numbers it can check: gallons × price has to match the total. "
                        + "Receipts work best. For the pump, get close so the display fills the photo, straight on and without glare."
                }
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    #if os(iOS)
    private func openLiveScanner() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            showingLive = true
        case .notDetermined:
            if await AVCaptureDevice.requestAccess(for: .video) { showingLive = true }
        default:
            problem = "Fuel Log needs the camera to scan the pump. Turn it on in Settings › Apps › Fuel Log › Camera, "
                + "or use From Photo instead."
        }
    }
    #endif
}

/// "Read from your photo: 11.338 gal × $3.199 = $36.27" under the scan buttons.
struct ScanResultNote: View {
    let reading: PumpReading

    var body: some View {
        if let g = reading.gallons, let p = reading.pricePerGallon, let t = reading.total {
            Label {
                Text("Filled in \(Fmt.gallons(g)) gal × \(Fmt.price(p)) = \(Fmt.money(t)). The numbers add up, but give them a glance.")
            } icon: {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
            }
            .font(.footnote)
        }
    }
}

#if os(iOS)
/// The live camera: keeps reading what it sees, and closes itself the moment a frame's gallons,
/// price and total add up.
struct LiveScanSheet: View {
    let onRead: (PumpReading) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var capturing = false
    @State private var controller: DataScannerViewController?
    @State private var note = "Point at the pump display or your receipt."

    var body: some View {
        ZStack {
            LivePumpScanner(controller: $controller) { reading in
                #if os(iOS)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                #endif
                onRead(reading)
            }
            .ignoresSafeArea()

            VStack {
                HStack {
                    Button("Cancel") { dismiss() }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    Spacer()
                }
                .padding()
                Spacer()
                VStack(spacing: 14) {
                    Text(note)
                        .font(.callout.weight(.medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.black.opacity(0.55), in: .capsule)
                    Button {
                        Task { await captureStill() }
                    } label: {
                        Label(capturing ? "Reading…" : "Take Photo Instead", systemImage: "camera.shutter.button")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(capturing || controller == nil)
                }
                .padding(.bottom, 32)
            }
        }
    }

    /// A sharper still, read with the fuller set of passes, for displays the live view can't manage.
    private func captureStill() async {
        guard let controller else { return }
        capturing = true
        defer { capturing = false }
        guard let photo = try? await controller.capturePhoto(), let data = photo.jpegData(compressionQuality: 0.95),
              let reading = try? await PumpScanner.read(imageData: data) else { return }
        if reading.verified {
            onRead(reading)
        } else {
            note = "Still couldn't check the numbers. Get closer, avoid glare, or try the receipt."
        }
    }
}

/// VisionKit's live text scanner, feeding each update to `PumpParser`.
struct LivePumpScanner: UIViewControllerRepresentable {
    @Binding var controller: DataScannerViewController?
    let onRead: (PumpReading) -> Void

    static var isSupported: Bool { DataScannerViewController.isSupported }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.text(languages: ["en-US"])],
                                                qualityLevel: .accurate,
                                                recognizesMultipleItems: true,
                                                isHighFrameRateTrackingEnabled: false,
                                                isPinchToZoomEnabled: true,
                                                isGuidanceEnabled: false,
                                                isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        Task { @MainActor in
            try? scanner.startScanning()
            controller = scanner
        }
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onRead: onRead) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onRead: (PumpReading) -> Void
        private var done = false

        init(onRead: @escaping (PumpReading) -> Void) { self.onRead = onRead }

        func dataScanner(_ scanner: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
            check(scanner, allItems)
        }

        func dataScanner(_ scanner: DataScannerViewController, didUpdate updated: [RecognizedItem], allItems: [RecognizedItem]) {
            check(scanner, allItems)
        }

        private func check(_ scanner: DataScannerViewController, _ items: [RecognizedItem]) {
            guard !done else { return }
            let size = scanner.view.bounds.size
            guard size.width > 0, size.height > 0 else { return }
            let lines: [ScannedLine] = items.compactMap { item in
                guard case .text(let text) = item else { return nil }
                let b = text.bounds
                let xs = [b.topLeft.x, b.topRight.x, b.bottomLeft.x, b.bottomRight.x]
                let ys = [b.topLeft.y, b.topRight.y, b.bottomLeft.y, b.bottomRight.y]
                let box = CGRect(x: xs.min()! / size.width, y: ys.min()! / size.height,
                                 width: (xs.max()! - xs.min()!) / size.width, height: (ys.max()! - ys.min()!) / size.height)
                return ScannedLine([text.transcript], box: box)
            }
            .sorted { a, b in
                guard let x = a.box, let y = b.box else { return false }
                return abs(x.midY - y.midY) > min(x.height, y.height) * 0.5 ? x.midY < y.midY : x.minX < y.minX
            }
            let reading = PumpParser.parse(lines)
            guard reading.verified else { return }
            done = true
            scanner.stopScanning()
            onRead(reading)
        }
    }
}
#endif
