import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import FuelLogCore

/// Decoded photos kept in memory, keyed by photo ID and size, so scrolling the sidebar stays smooth.
@MainActor
final class PhotoCache {
    static let shared = PhotoCache()
    private var images: [String: CGImage] = [:]

    subscript(key: String) -> CGImage? {
        get { images[key] }
        set { images[key] = newValue }
    }
}

/// A vehicle's photo, filling its frame. Shows nothing until the picture is loaded
/// (or while iCloud is still downloading it), so put it over a background.
struct VehiclePhoto: View {
    @Environment(LogStore.self) private var store
    let photoID: UUID
    /// Longest side to decode, in pixels. Keep it small for thumbnails.
    var maxPixel = 1200
    /// `.fit` shows the whole picture, e.g. a card scan.
    var contentMode: ContentMode = .fill
    @State private var image: CGImage?

    var body: some View {
        let key = "\(photoID)-\(maxPixel)"
        Color.clear
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .transition(.opacity)
                }
            }
            .clipped()
            .task(id: "\(key)-\(store.photoRevision)") {
                if let cached = PhotoCache.shared[key] {
                    image = cached
                    return
                }
                if let loaded = await store.loadPhoto(photoID, maxPixel: maxPixel) {
                    PhotoCache.shared[key] = loaded
                    withAnimation(.easeOut(duration: 0.2)) { image = loaded }
                }
            }
    }
}

/// Lets the user pick a car photo from Photos or (on the Mac especially) from a file.
/// Hands back a ready-to-save JPEG.
struct PhotoPickerMenu<Label: View>: View {
    let onPick: (Data) -> Void
    @ViewBuilder var label: Label
    @State private var item: PhotosPickerItem?
    @State private var showingPhotos = false
    @State private var showingFiles = false

    var body: some View {
        Menu {
            Button("Photo Library…", systemImage: "photo.on.rectangle") { showingPhotos = true }
            Button("Choose File…", systemImage: "folder") { showingFiles = true }
        } label: {
            label
        }
        .photosPicker(isPresented: $showingPhotos, selection: $item, matching: .images)
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image]) { result in
            guard let url = try? result.get() else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) { deliver(data) }
        }
        .onChange(of: item) { _, new in
            guard let new else { return }
            Task {
                if let data = try? await new.loadTransferable(type: Data.self) { deliver(data) }
                item = nil
            }
        }
    }

    private func deliver(_ data: Data) {
        Task.detached(priority: .userInitiated) {
            guard let jpeg = PhotoProcessing.jpeg(from: data) else { return }
            await MainActor.run { onPick(jpeg) }
        }
    }
}
