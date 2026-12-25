import Photos
import SwiftUI
import UniformTypeIdentifiers

struct PNGFile: FileDocument {
    static var readableContentTypes: [UTType] { [.png] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

private enum EditorPanel: Identifiable {
    case style, note, text(Mark), share(URL), layers, cropImage(Mark)
    var id: String {
        switch self {
        case .layers: return "layers"
        case .cropImage(let mark): return "crop-" + mark.id.uuidString
        case .style: return "style"
        case .note: return "note"
        case .text(let mark): return mark.id.uuidString
        case .share(let url): return url.path
        }
    }
}

private struct ExportSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct CanvasViewportKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct MobileEditor: View {
    let session: DraftSession
    let inExtension: Bool
    let finish: () -> Void
    @ObservedObject private var doc: Document
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var retracted = false
    @State private var islandOnRight = false
    @Environment(\.scenePhase) private var phase
    @State private var panel: EditorPanel?
    @State private var constrain = false
    @State private var file: PNGFile?
    @State private var addingImages = false
    @State private var savingFile = false
    @State private var exportURL: URL?
    @State private var error: String?
    @State private var photoError: String?
    @State private var exporting: Export?
    @State private var copied = false
    @State private var dirty = false
    @State private var confirmingClose = false

    init(session: DraftSession, inExtension: Bool = false, finish: @escaping () -> Void) {
        self.session = session
        self.inExtension = inExtension
        self.finish = finish
        doc = session.document
    }

    private var hint: String {
        if doc.cropRect != nil { return "Drag edges to crop or extend" }
        if doc.selectedMark?.tool == .image { return Tool.image.hint }
        if doc.selectedArrow != nil { return "Drag a handle to reshape" }
        switch doc.tool {
        case .image: return Tool.image.hint
        case .loupe: return "Drag from a detail to place its lens. Drag the lens to move it."
        case .arrow: return "Drag to point"
        case .select: return "Drag a mark · Pinch to zoom"
        case .pen: return "Draw on the image"
        case .rectangle: return constrain ? "Drag to draw a square" : "Drag to draw a box"
        case .ellipse: return constrain ? "Drag to draw a circle" : "Drag to draw an ellipse"
        case .guide: return "Touch to place a guide"
        case .text: return "Touch to place text"
        }
    }

    var body: some View {
        GeometryReader { safe in
            GeometryReader { screen in
                let side = screen.size.width > screen.size.height
                let leadingDock = side && islandOnRight && safe.safeAreaInsets.trailing > 0
                let axis = side ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                let length = side ? screen.size.height : safe.size.width
                axis {
                    if leadingDock && !retracted {
                        toolbar(side: true, leading: true, length: length, insets: safe.safeAreaInsets)
                    }
                    Color.clear
                        .allowsHitTesting(false)
                        .anchorPreference(key: CanvasViewportKey.self, value: .bounds) { $0 }
                    if !leadingDock && !retracted {
                        toolbar(side: side, leading: false, length: length, insets: safe.safeAreaInsets)
                    }
                }
                .backgroundPreferenceValue(CanvasViewportKey.self) { anchor in
                    GeometryReader { surface in
                        if doc.image == nil {
                            ProgressView("Opening image…").frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else if let anchor {
                            let viewport = surface[anchor]
                            let insets = safe.safeAreaInsets
                            let safeFrame = CGRect(origin: .zero, size: surface.size).inset(by:
                                UIEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing))
                            TouchCanvas(document: doc, displayImage: session.displayImage, constrainShape: constrain,
                                        viewport: viewport, fittedViewport: viewport.intersection(safeFrame),
                                        updateIslandSide: { islandOnRight = $0 }, editNote: { panel = .note }) { panel = .text($0) }
                                .accessibilityHint(hint + ". Pinch to zoom and pan with two fingers.")
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(canvasColor)
                        }
                    }
                }
                .overlay(alignment: leadingDock ? .bottomLeading : .bottomTrailing) {
                    if retracted {
                        retractButton(side: side, leading: leadingDock)
                            .frame(width: 44, height: 44)
                            .background(.regularMaterial, in: Circle())
                            .padding(6)
                            .padding(safe.safeAreaInsets)
                    }
                }
            }
            .ignoresSafeArea(.container)
        }
        .disabled(exporting != nil || addingImages)
        .overlay {
            if addingImages {
                ProgressView("Adding images…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            } else if let exporting {
                ProgressView(exporting == .photos ? "Saving to Photos…" : "Preparing PNG…")
                    .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .buttonStyle(.plain)
        .background(Color(uiColor: .systemBackground))
        .sheet(item: $panel, onDismiss: clearExport) { panel in
            switch panel {
            case .layers: ImageLayersPanel(document: doc)
            case .cropImage(let mark):
                ImageCropPanel(mark: mark) { updated in
                    doc.commit(doc.marks.map { $0.id == updated.id ? updated : $0 })
                }
            case .style: StylePanel(doc: doc, constrain: $constrain)
            case .note:
                TextPanel(title: "Footer note", value: doc.blurb, placeholder: "Add a note below the image", allowsEmpty: true) { doc.blurb = $0 }
            case .text(let original):
                TextPanel(title: "Annotation text", value: original.text, placeholder: "Type your annotation") { value in
                    var mark = original
                    mark.text = value
                    if doc.marks.contains(where: { $0.id == mark.id }) {
                        doc.commit(doc.marks.map { $0.id == mark.id ? mark : $0 })
                    } else { doc.commit(doc.marks + [mark]) }
                    doc.selected = mark.id
                    doc.tool = .select
                }
            case .share(let url): ExportSheet(url: url)
            }
        }
        .fileExporter(isPresented: $savingFile, document: file, contentType: .png, defaultFilename: "SnapNote") { result in
            file = nil
            if case .failure(let failure) = result { error = failure.localizedDescription }
        }
        .background {
            // Start tracking only after the extension has loaded the initial document.
            if doc.image != nil {
                Color.clear
                    .onReceive(doc.$marks.dropFirst()) { _ in dirty = true }
                    .onReceive(doc.$blurb.dropFirst()) { _ in dirty = true }
                    .onReceive(doc.$image.dropFirst()) { _ in dirty = true }
            }
        }
        .alert("Save changes before closing?", isPresented: $confirmingClose) {
            Button("Save Draft and Close") { if save() { finish() } }
            Button("Discard Changes", role: .destructive) { finish() }
            Button("Keep Editing", role: .cancel) {}
        }
        .onChange(of: phase) { _, phase in if phase == .background && dirty { _ = save() } }
        .interactiveDismissDisabled(dirty || doc.cropRect != nil || exporting != nil || addingImages)
        .alert("SnapNote", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") {} } message: { Text(error ?? "") }
        .alert("Couldn’t Save to Photos", isPresented: Binding(get: { photoError != nil }, set: { if !$0 { photoError = nil } })) {
            Button("Keep Editing", role: .cancel) {}
            Button("Close", action: finish)
        } message: {
            Text("Your draft is saved. " + (photoError ?? ""))
        }
    }

    private var canvasColor: Color {
        colorScheme == .dark ? Color(white: 0.058) : Color(white: 0.93)
    }

    private var dockColor: Color {
        colorScheme == .dark ? Color(white: 0.135) : Color(uiColor: .systemBackground)
    }

    private enum DockItem: Hashable {
        case tool(Tool)
        case close, crop, style, note, edit, delete, undo, redo, copy, addImage, share, done, retract
        case cancelCrop, resetCrop, applyCrop
    }

    private var tools: [DockItem] {
        [Tool.select, .arrow, .pen, .rectangle, .ellipse, .guide, .text, .loupe].map(DockItem.tool)
    }

    private var actions: [DockItem] {
        [.undo, .redo, .edit, .delete, .copy, .addImage] + (inExtension ? [] : [.share]) + [.done]
    }

    private func toolbar(side: Bool, leading: Bool, length: CGFloat, insets: EdgeInsets) -> some View {
        let room = min(620, length)
        let crop = doc.cropRect != nil
        let columns = room >= 460 ? 2 : 3
        // Keep every button inside the rounded glass while the rail color reaches the edge.
        let outerInset = side ? max(10, ceil(max(insets.leading, insets.trailing) / 3)) : 0
        let endInset = side ? max(18, outerInset + 6) : 0
        let width = side ? (crop ? 48 : 132) + 6 + outerInset : room
        let gridRows = columns == 2 ? 9 : 7
        let rowHeight = min(48, (room - 2 * endInset - 7) / CGFloat(gridRows))
        let main: [DockItem] = tools + (columns == 3 ? [.crop] : [.crop, .style])
        let utility: [DockItem] = [.close] + (columns == 3 ? [.style, .note] : [.note]) + actions + [.retract]
        return VStack(spacing: 0) {
            if side { Spacer(minLength: 0) }
            if crop {
                dockGrid([.cancelCrop, .resetCrop, .applyCrop, .retract], columns: side ? 1 : 4,
                         height: 46, captions: true, side: side, leading: leading)
            } else if side {
                dockGrid(main, columns: columns, height: rowHeight, captions: true, side: true, leading: leading)
                Divider().padding(.horizontal, 5).padding(.vertical, 3)
                dockGrid(utility, columns: 3, height: rowHeight, captions: false, side: true, leading: leading)
            } else {
                let wide = room >= 440
                let first: [DockItem] = wide ? tools + [.crop, .style] : tools
                dockGrid(first, columns: first.count, height: 46, captions: true, side: false, leading: false)
                Divider().padding(.horizontal, 9)
                let items: [DockItem] = [.close] + (wide ? [.note] : [.crop, .style, .note]) + actions + [.retract]
                if wide {
                    dockGrid(items, columns: items.count, height: 44, captions: false, side: false, leading: false)
                } else {
                    let split = (items.count + 1) / 2
                    dockGrid(Array(items.prefix(split)), columns: split, height: 44, captions: false, side: false, leading: false)
                    dockGrid(Array(items.dropFirst(split)), columns: items.count - split, height: 44, captions: false, side: false, leading: false)
                }
            }
            if side { Spacer(minLength: 0) }
        }
        .padding(.leading, side ? (leading ? outerInset : 6) : 0)
        .padding(.trailing, side ? (leading ? 6 : outerInset) : 0)
        .padding(.vertical, endInset)
        .frame(width: width)
        .frame(maxWidth: side ? nil : .infinity, maxHeight: side ? .infinity : nil)
        .padding(.bottom, side ? 0 : max(0, insets.bottom - 8))
        .background(dockColor)
        .overlay(alignment: side ? (leading ? .trailing : .leading) : .top) {
            Rectangle().fill(Color.primary.opacity(0.12))
                .frame(width: side ? 0.5 : nil, height: side ? nil : 0.5)
                .allowsHitTesting(false)
        }
    }

    private func dockGrid(_ items: [DockItem], columns: Int, height: CGFloat, captions: Bool,
                          side: Bool, leading: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columns), spacing: 0) {
            ForEach(items, id: \.self) { item in
                dockButton(item, captions: captions, side: side, leading: leading)
                    .frame(height: height)
                    .disabled(doc.image == nil && item != .close)
            }
        }
    }

    @ViewBuilder private func dockButton(_ item: DockItem, captions: Bool, side: Bool, leading: Bool) -> some View {
        switch item {
        case .close:
            command("Close", "xmark", captions: captions) {
                if dirty { confirmingClose = true } else { finish() }
            }
            .accessibilityIdentifier(inExtension ? "closeSharedEditor" : "closeEditor")
        case .tool(let tool):
            let symbol = tool == .select ? "hand.point.up.left" : tool == .guide ? "ruler" : tool.symbol
            command(tool.rawValue, symbol, captions: true, selected: doc.tool == tool) {
                doc.tool = tool
                doc.selected = nil
            }
        case .style:
            if doc.selectedMark?.tool == .image {
                command("Layers", "square.stack.3d.up", captions: captions, label: "Image layers") { panel = .layers }
            } else {
                command("Style", "circle.inset.filled", captions: captions, ink: Color(uiColor: doc.selectedMark?.color ?? doc.color)) { panel = .style }
            }
        case .crop:
            if let mark = doc.selectedMark, mark.tool == .image {
                command("Crop", "crop", captions: captions, label: "Crop selected image") { panel = .cropImage(mark) }
            } else {
                command("Crop", "crop", captions: captions, label: "Crop or extend") { doc.beginCrop() }
            }
        case .note:
            command("Note", "note.text", captions: captions, label: doc.blurb.isEmpty ? "Add footer note" : "Edit footer note") { panel = .note }
                .accessibilityValue(doc.blurb)
        case .edit:
            command("Edit", "character.cursor.ibeam", captions: captions, label: "Edit text") {
                if let mark = doc.selectedMark { panel = .text(mark) }
            }.disabled(doc.selectedMark?.tool != .text)
        case .delete:
            command("Delete", "trash", captions: captions, label: "Delete annotation") { doc.deleteSelected() }.disabled(doc.selected == nil)
        case .undo: command("Undo", "arrow.uturn.backward", captions: captions) { doc.undo() }.disabled(!doc.canUndo)
        case .redo: command("Redo", "arrow.uturn.forward", captions: captions) { doc.redo() }.disabled(!doc.canRedo)
        case .copy: command(copied ? "Copied" : "Copy", copied ? "checkmark" : "doc.on.doc", captions: captions, label: "Copy image") { export(.copy) }
        case .addImage:
            AddImageMenu(hasLayers: doc.marks.contains { $0.tool == .image }, showLayers: { panel = .layers },
                         insert: doc.insertImages, loading: $addingImages, error: $error)
        case .share: command("Share", "square.and.arrow.up", captions: captions, label: "Share PNG") { export(.share) }
        case .done:
            command("Photos", "checkmark.circle.fill", captions: captions, label: "Save to Photos", prominent: true) {
                export(.photos)
            }
            .contextMenu {
                Button("Save PNG to Files", systemImage: "folder") { export(.files) }
                Button("Save Draft and Close", systemImage: "tray.and.arrow.down") { if save() { finish() } }
            }
        case .retract: retractButton(side: side, leading: leading)
        case .cancelCrop: command("Cancel", "xmark", captions: true) { doc.cropRect = nil }
        case .resetCrop: command("Reset", "arrow.counterclockwise", captions: true) { doc.beginCrop() }
        case .applyCrop:
            command("Apply", "checkmark", captions: true, label: "Apply crop", prominent: true) {
                do { try doc.applyCrop() } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func command(_ title: String, _ symbol: String, captions: Bool, label: String? = nil, selected: Bool = false,
                         prominent: Bool = false, ink: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: prominent ? 23 : 18, weight: .medium))
                    .frame(height: 21)
                    .foregroundStyle(ink ?? (prominent ? Color.accentColor : selected ? dockColor : .primary))
                if captions {
                    Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(selected ? dockColor : .primary)
                }
            }
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary)
                        .padding(.horizontal, 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(label ?? title)
        .accessibilityShowsLargeContentViewer { Label(label ?? title, systemImage: symbol) }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func retractButton(side: Bool, leading: Bool) -> some View {
        let symbol = side ? (retracted == leading ? "chevron.right" : "chevron.left")
                          : (retracted ? "chevron.up" : "chevron.down")
        return Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { retracted.toggle() }
        } label: {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                .frame(width: 30, height: 24).background(.quaternary, in: Capsule())
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }.accessibilityLabel(retracted ? "Show toolbar" : "Hide toolbar")
    }

    private func save() -> Bool {
        do { try session.save(); dirty = false; return true }
        catch { self.error = error.localizedDescription; return false }
    }
    private enum Export { case share, files, copy, photos }
    private func export(_ target: Export) {
        guard exporting == nil, let source = doc.image else { return }
        if target == .photos && !save() { return }
        let marks = doc.marks, scale = doc.pixelScale, note = doc.blurb
        exporting = target
        Task {
            defer { exporting = nil }
            do {
                if target == .photos {
                    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                    guard status == .authorized || status == .limited else {
                        photoError = "Allow SnapNote to add photos in Settings, or hold the blue checkmark to save to Files."
                        return
                    }
                }
                let png = try await Task.detached(priority: .userInitiated) {
                    let image = try Renderer.render(image: source, marks: marks,
                                                    scale: scale, note: note)
                    guard let data = image.pngData() else { throw Renderer.ExportError.encoding }
                    return data
                }.value
                try await deliver(png, to: target)
            } catch {
                if target == .photos { photoError = error.localizedDescription }
                else { self.error = error.localizedDescription }
            }
        }
    }
    private func deliver(_ png: Data, to target: Export) async throws {
        switch target {
        case .photos:
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
            }
            finish()
        case .files: file = PNGFile(data: png); savingFile = true
        case .copy:
            UIPasteboard.general.setData(png, forPasteboardType: UTType.png.identifier)
            copied = true
            Task { try? await Task.sleep(for: .seconds(2)); copied = false }
        case .share:
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent("SnapNote.png")
            try png.write(to: url)
            exportURL = url
            panel = .share(url)
        }
    }
    private func clearExport() {
        if let exportURL { try? FileManager.default.removeItem(at: exportURL.deletingLastPathComponent()); self.exportURL = nil }
    }
}
