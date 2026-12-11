import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

@main
struct SnapNoteApp: App {
    var body: some Scene { WindowGroup { DraftsView() } }
}

extension DraftSession: Identifiable {}

struct DraftsView: View {
    @State private var items: [DraftItem] = []
    @State private var session: DraftSession?
    @State private var photo: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var files = false
    @State private var loading = false
    @State private var error: String?
    @State private var deleting: DraftItem?
    @Environment(\.scenePhase) private var phase
    @ScaledMetric private var markSize: CGFloat = 49

    var body: some View {
        NavigationStack {
            Group {
                if loading { ProgressView("Opening image…") }
                else if items.isEmpty {
                    VStack(spacing: 13) {
                        Image(systemName: "photo.badge.arrow.down").font(.system(size: markSize, weight: .light)).foregroundStyle(.tint)
                        Text("Open an image").font(.title2.bold())
                        Text("Choose a photo, or share an image to SnapNote from another app.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 285)
                        PhotosPicker(selection: $photo, matching: .images) { Label("Choose photo", systemImage: "photo") }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).padding(.top, 4)
                        Button("Try the sample", action: sample).font(.subheadline).padding(.vertical, 6)
                    }.padding()
                } else {
                    List {
                        ForEach(items) { item in
                            Button {
                                do { session = try DraftSession(folder: item.id) } catch { self.error = error.localizedDescription }
                            } label: {
                                HStack(spacing: 14) {
                                    Group {
                                        if let thumb = item.thumbnail { Image(uiImage: thumb).resizable().scaledToFit() }
                                        else { Image(systemName: "photo") }
                                    }.frame(width: 80, height: 60).background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.modified, format: .dateTime.month(.abbreviated).day().year()).font(.headline)
                                        Text(item.modified, format: .dateTime.hour().minute()).foregroundStyle(.secondary).font(.subheadline)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.tertiary).font(.caption)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("draft")
                                .swipeActions { Button("Delete", role: .destructive) { deleting = item } }
                        }
                    }.listStyle(.plain)
                }
            }
            .navigationTitle(items.isEmpty ? "SnapNote" : "Drafts")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Choose photo", systemImage: "photo") { showPhotos = true }
                        Button("Open from Files", systemImage: "folder") { files = true }
                        Button("Paste image", systemImage: "doc.on.clipboard") {
                            guard let image = UIPasteboard.general.image, let bytes = image.pngData() else {
                                error = "Copy an image, then try Paste image again."; return
                            }
                            open(bytes)
                        }
                        Button("Try the sample", systemImage: "photo.on.rectangle", action: sample)
                    } label: { Image(systemName: "plus").accessibilityLabel("Open image") }.disabled(loading)
                }
            }
        }
        .onAppear(perform: reload)
        .onChange(of: phase) { _, phase in if phase == .active { reload() } }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            loading = true
            Task {
                defer { loading = false; photo = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw MobileImage.Failure.unreadable }
                    open(data)
                } catch { self.error = error.localizedDescription }
            }
        }
        .photosPicker(isPresented: $showPhotos, selection: $photo, matching: .images)
        .fileImporter(isPresented: $files, allowedContentTypes: [.image]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                open(try Data(contentsOf: url, options: .mappedIfSafe))
            } catch { if (error as NSError).code != NSUserCancelledError { self.error = error.localizedDescription } }
        }
        .fullScreenCover(item: $session, onDismiss: reload) { draft in
            MobileEditor(session: draft) { session = nil }
        }
        .alert("SnapNote", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") {}
        } message: { Text(error ?? "") }
        .confirmationDialog("Delete this draft?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { item in
            Button("Delete draft", role: .destructive) {
                do { try FileManager.default.removeItem(at: item.id); reload() } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func reload() {
        do { items = try DraftSession.items() } catch { self.error = error.localizedDescription }
    }
    private func sample() {
        guard let bytes = UIImage(named: "Sample")?.pngData() else { error = "The sample could not be opened."; return }
        open(bytes)
    }
    private func open(_ bytes: Data) {
        do { session = try DraftSession(data: bytes) } catch { self.error = error.localizedDescription }
    }
}
