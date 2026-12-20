import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import FuelLogCore

/// Buttons that fill a fill-up from a receipt: the camera, or a photo or file. Everything is read
/// on the device by the system's own text recognition; nothing is sent anywhere.
struct ScanButtons: View {
    let tint: Color
    let onRead: (PumpReading) -> Void
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var showingCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        HStack(spacing: 10) {
            #if os(iOS)
            if DocumentCamera.isSupported {
                Button { showingCamera = true } label: {
                    Label("Scan Receipt", systemImage: "camera.viewfinder").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(working)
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
        // Buttons in a narrow row can drop their icon; keep both buttons alike.
        .labelStyle(.titleAndIcon)
        .symbolRenderingMode(.monochrome)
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
        .fullScreenCover(isPresented: $showingCamera) {
            DocumentCamera(maxPages: 1) { pages in
                showingCamera = false
                if let page = pages.first { read(page) }
            }
            .ignoresSafeArea()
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
                    problem = "Tankful only fills in numbers it can check: amount × price has to match the total. "
                        + "Use a clear, flat photo of the whole receipt."
                }
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

/// "Read from your photo: 11.338 gal × $3.199 = $36.27" under the scan buttons.
struct ScanResultNote: View {
    let reading: PumpReading

    var body: some View {
        if let g = reading.gallons, let p = reading.pricePerGallon, let t = reading.total {
            Label {
                Text("Filled in \(g.formatted()) × \(p.formatted()) = \(Fmt.money(t)). The numbers add up, but give them a glance.")
            } icon: {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
            }
            .font(.footnote)
        }
    }
}
