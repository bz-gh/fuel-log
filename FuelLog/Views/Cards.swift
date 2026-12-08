import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import FuelLogCore
#if os(iOS)
import VisionKit
#endif

/// The front and back of a card (license, insurance card, registration): tap an empty side to
/// scan or pick a picture, tap a picture to see it full size.
struct CardPhotoPair: View {
    let title: String
    let photos: CardPhotos?
    var sides: [CardPhotos.Side] = [.front, .back]
    var tint: Color = Theme.accent
    /// Title of the full-size view, e.g. "Jordan Taylor's License". Defaults to `title`.
    var viewerTitle: String?
    /// Saves (or, with nil, removes) one side.
    let onSet: (Data?, CardPhotos.Side) -> Void

    @State private var target: CardPhotos.Side = .front
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var scanning = false
    @State private var photoItem: PhotosPickerItem?
    @State private var viewing: CardPhotos.Side?
    @State private var lock = PrivacyLock.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                #if os(iOS)
                if DocumentCamera.isSupported, sides.count > 1, photos?.isEmpty ?? true {
                    Button {
                        target = .front
                        scanning = true
                    } label: {
                        Label("Scan", systemImage: "doc.viewfinder").font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                }
                #endif
            }
            HStack(spacing: 10) {
                ForEach(sides, id: \.self) { side in
                    slot(side)
                }
                if sides.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
            }
        }
        .tint(tint)
        .photosPicker(isPresented: $showingPhotos, selection: $photoItem, matching: .images)
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image]) { result in
            guard let url = try? result.get() else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) { deliver([data], from: target) }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { deliver([data], from: target) }
                photoItem = nil
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $scanning) {
            DocumentCamera { pages in
                scanning = false
                deliver(pages, from: target)
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $viewing) { side in
            CardViewer(title: viewerTitle ?? title, photos: photos ?? CardPhotos(), start: side)
        }
        #else
        .sheet(item: $viewing) { side in
            CardViewer(title: viewerTitle ?? title, photos: photos ?? CardPhotos(), start: side)
        }
        #endif
    }

    @ViewBuilder
    private func slot(_ side: CardPhotos.Side) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        if let id = photos?[side] {
            Button { view(side) } label: {
                Color.primary.opacity(0.06)
                    .overlay {
                        VehiclePhoto(photoID: id, maxPixel: 600)
                            .blur(radius: lock.isOpen ? 0 : 14)
                            .overlay {
                                if !lock.isOpen {
                                    Image(systemName: "lock.fill").font(.title3).foregroundStyle(.white).shadow(radius: 3)
                                }
                            }
                    }
                    .aspectRatio(1.586, contentMode: .fit)
                    .clipShape(shape)
                    .overlay(alignment: .bottomLeading) {
                        Text(side.title)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.45), in: .capsule)
                            .padding(6)
                    }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .contextMenu {
                Button("View", systemImage: "eye") { view(side) }
                sourceButtons(side, replacing: true)
                Divider()
                Button("Remove", systemImage: "trash", role: .destructive) { onSet(nil, side) }
            }
            .accessibilityLabel("\(title), \(side.title.lowercased())")
        } else {
            Menu {
                sourceButtons(side, replacing: false)
            } label: {
                // Card-shaped next to a picture; a slim button while there are none.
                let isEmpty = photos?.isEmpty ?? true
                Group {
                    if isEmpty {
                        Color.clear.frame(maxWidth: .infinity).frame(height: 48)
                    } else {
                        Color.clear.aspectRatio(1.586, contentMode: .fit)
                    }
                }
                    .overlay {
                        shape
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .foregroundStyle(.tertiary)
                    }
                    .overlay {
                        Label("Add \(side.title)", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tint)
                    }
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .frame(maxWidth: .infinity)
        }
    }

    private func view(_ side: CardPhotos.Side) {
        Task { if await lock.unlockIfNeeded() { viewing = side } }
    }

    @ViewBuilder
    private func sourceButtons(_ side: CardPhotos.Side, replacing: Bool) -> some View {
        #if os(iOS)
        if DocumentCamera.isSupported {
            Button(replacing ? "Scan Again" : "Scan with Camera", systemImage: "doc.viewfinder") {
                target = side
                scanning = true
            }
        }
        #endif
        Button("Photo Library…", systemImage: "photo.on.rectangle") {
            target = side
            showingPhotos = true
        }
        Button("Choose File…", systemImage: "folder") {
            target = side
            showingFiles = true
        }
    }

    /// Saves the first picture to `side`; a second page (scanning front then back) goes on the back.
    private func deliver(_ pages: [Data], from side: CardPhotos.Side) {
        let order = side == .front ? sides : [side]
        Task.detached(priority: .userInitiated) {
            let jpegs = pages.prefix(order.count).compactMap { PhotoProcessing.jpeg(from: $0, maxPixel: 2048, quality: 0.85) }
            await MainActor.run {
                for (jpeg, s) in zip(jpegs, order) { onSet(jpeg, s) }
            }
        }
    }
}

extension CardPhotos.Side: Identifiable {
    public var id: String { rawValue }
}

/// A card full size, to read it or hand the phone over. Switches between front and back.
struct CardViewer: View {
    let title: String
    let photos: CardPhotos
    @State var start: CardPhotos.Side
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let id = photos[start] {
                    VehiclePhoto(photoID: id, maxPixel: 2400, contentMode: .fit)
                        .id(id)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding()
                }
                if photos.all.count > 1 {
                    Picker("Side", selection: $start) {
                        ForEach(CardPhotos.Side.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 260)
                    .padding(.bottom)
                }
            }
            #if os(macOS)
            .frame(minWidth: 520, minHeight: 400)
            #endif
            .background(Color.black.ignoresSafeArea())
            .colorScheme(.dark)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

#if os(iOS)
/// The system document camera: finds the card's edges, straightens it and crops it.
/// Scanning two pages fills the front and then the back.
struct DocumentCamera: UIViewControllerRepresentable {
    var maxPages = 2
    let onScan: ([Data]) -> Void

    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(maxPages: maxPages, onScan: onScan) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let maxPages: Int
        let onScan: ([Data]) -> Void
        init(maxPages: Int, onScan: @escaping ([Data]) -> Void) {
            self.maxPages = maxPages
            self.onScan = onScan
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let pages = (0..<min(scan.pageCount, maxPages)).compactMap { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.9) }
            onScan(pages)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onScan([]) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { onScan([]) }
    }
}
#endif

/// A card a Siri shortcut asked for: behind the lock if it's on, and a hint if there's no picture yet.
struct CardRequestView: View {
    let request: CardRequest
    @State private var lock = PrivacyLock.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let first = request.photos.all.first, lock.isOpen {
            CardViewer(title: request.title, photos: request.photos, start: request.photos.front == first ? .front : .back)
        } else {
            NavigationStack {
                Group {
                    if request.photos.isEmpty {
                        ContentUnavailableView("No Picture Yet", systemImage: "photo.badge.plus", description: Text(request.emptyHint))
                    } else {
                        LockedView(title: "Locked").task { await lock.authenticate() }
                    }
                }
                .navigationTitle(request.title)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            }
        }
    }
}
