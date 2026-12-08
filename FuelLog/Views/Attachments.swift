import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import FuelLogCore

/// Photos being edited in a form: the ones already saved, plus new ones that are only written
/// when the form is saved (so Cancel leaves nothing behind).
struct AttachmentDraft: Equatable {
    var kept: [UUID]
    var added: [Data] = []
    let original: [UUID]

    init(_ ids: [UUID]?) {
        kept = ids ?? []
        original = ids ?? []
    }

    var isEmpty: Bool { kept.isEmpty && added.isEmpty }
    var count: Int { kept.count + added.count }

    /// Writes new photos, deletes removed ones, and returns the IDs to store on the record.
    @MainActor
    func commit(to store: LogStore) -> [UUID]? {
        let removed = Set(original).subtracting(kept)
        store.deletePhotos(Array(removed))
        let ids = kept + store.savePhotos(added)
        return ids.isEmpty ? nil : ids
    }
}

/// A row of thumbnails with an Add button: scan a document, pick photos, or choose a file.
struct AttachmentEditor: View {
    @Binding var draft: AttachmentDraft
    var addTitle = "Add Photo"
    @State private var items: [PhotosPickerItem] = []
    @State private var showingPhotos = false
    @State private var showingFiles = false
    @State private var scanning = false
    @State private var viewing: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !draft.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(Array(draft.kept.enumerated()), id: \.element) { index, id in
                            thumb { VehiclePhoto(photoID: id, maxPixel: 300) } onTap: { viewing = index } onRemove: {
                                draft.kept.removeAll { $0 == id }
                            }
                        }
                        ForEach(Array(draft.added.enumerated()), id: \.offset) { index, data in
                            thumb {
                                if let image = PhotoProcessing.thumbnail(data, maxPixel: 300) {
                                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                                }
                            } onTap: { viewing = draft.kept.count + index } onRemove: {
                                draft.added.remove(at: index)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
            }
            Menu {
                #if os(iOS)
                if DocumentCamera.isSupported {
                    Button("Scan Document", systemImage: "doc.viewfinder") { scanning = true }
                }
                #endif
                Button("Photo Library…", systemImage: "photo.on.rectangle") { showingPhotos = true }
                Button("Choose File…", systemImage: "folder") { showingFiles = true }
            } label: {
                Label(addTitle, systemImage: "plus.circle.fill")
            }
        }
        .photosPicker(isPresented: $showingPhotos, selection: $items, maxSelectionCount: 10, matching: .images)
        .onChange(of: items) { _, picked in
            guard !picked.isEmpty else { return }
            Task {
                var datas: [Data] = []
                for item in picked { if let d = try? await item.loadTransferable(type: Data.self) { datas.append(d) } }
                items = []
                add(datas)
            }
        }
        .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard let urls = try? result.get() else { return }
            let datas = urls.compactMap { url -> Data? in
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return try? Data(contentsOf: url)
            }
            add(datas)
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $scanning) {
            DocumentCamera(maxPages: 10) { pages in
                scanning = false
                add(pages)
            }
            .ignoresSafeArea()
        }
        #endif
        .sheet(item: Binding(get: { viewing.map(GalleryStart.init) }, set: { viewing = $0?.index })) { start in
            PhotoGallery(draft: draft, start: start.index)
        }
    }

    private struct GalleryStart: Identifiable {
        let index: Int
        var id: Int { index }
    }

    private func add(_ datas: [Data]) {
        Task.detached(priority: .userInitiated) {
            let jpegs = datas.compactMap { PhotoProcessing.jpeg(from: $0, maxPixel: 2048, quality: 0.82) }
            await MainActor.run { draft.added.append(contentsOf: jpegs) }
        }
    }

    private func thumb<Content: View>(@ViewBuilder _ content: () -> Content, onTap: @escaping () -> Void,
                                      onRemove: @escaping () -> Void) -> some View {
        Button(action: onTap) {
            Color.primary.opacity(0.06)
                .overlay { content() }
                .frame(width: 72, height: 72)
                .clipShape(.rect(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.6))
                    .font(.title3)
            }
            .buttonStyle(.plain)
            .offset(x: 6, y: -6)
            .accessibilityLabel("Remove photo")
        }
    }
}

/// Saved photos and not-yet-saved ones, full size, one at a time.
struct PhotoGallery: View {
    let draft: AttachmentDraft
    @State var start: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Group {
                    if start < draft.kept.count {
                        VehiclePhoto(photoID: draft.kept[start], maxPixel: 2400, contentMode: .fit).id(draft.kept[start])
                    } else if let data = draft.added[safe: start - draft.kept.count],
                              let image = PhotoProcessing.thumbnail(data, maxPixel: 2400) {
                        Image(decorative: image, scale: 1).resizable().scaledToFit()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
                if draft.count > 1 {
                    HStack(spacing: 24) {
                        Button { start -= 1 } label: { Image(systemName: "chevron.left") }.disabled(start == 0)
                        Text("\(start + 1) of \(draft.count)").monospacedDigit()
                        Button { start += 1 } label: { Image(systemName: "chevron.right") }.disabled(start >= draft.count - 1)
                    }
                    .font(.headline)
                    .padding(.bottom)
                }
            }
            .background(Color.black.ignoresSafeArea())
            .colorScheme(.dark)
            #if os(macOS)
            .frame(minWidth: 520, minHeight: 440)
            #else
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationTitle("Photos")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
