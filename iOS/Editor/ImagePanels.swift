import PhotosUI
import SwiftUI

struct AddImageMenu: View {
    let hasLayers: Bool
    let showLayers: () -> Void
    let insert: ([Mark]) -> Void
    @Binding var loading: Bool
    @Binding var error: String?
    @State private var photos: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var showFiles = false

    var body: some View {
        Menu {
            Button("Choose Photos", systemImage: "photo.on.rectangle") { showPhotos = true }
            Button("Choose Files", systemImage: "folder") { showFiles = true }
            Button("Paste Image", systemImage: "doc.on.clipboard") {
                guard let image = UIPasteboard.general.image else {
                    error = "Copy an image first, then try again."
                    return
                }
                load {
                    guard let data = image.pngData() else { throw MobileImage.Failure.unreadable }
                    return [try Mark.importedImage(data: data)]
                }
            }
            if hasLayers {
                Divider()
                Button("Image Layers", systemImage: "square.stack.3d.up", action: showLayers)
            }
        } label: {
            Image(systemName: "photo.badge.plus")
                .font(.system(size: 18, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Add image")
        .photosPicker(isPresented: $showPhotos, selection: $photos, maxSelectionCount: nil,
                      selectionBehavior: .ordered, matching: .images)
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            load {
                var marks = [Mark]()
                for item in items {
                    guard let bytes = try await item.loadTransferable(type: Data.self) else {
                        throw MobileImage.Failure.unreadable
                    }
                    marks.append(try Mark.importedImage(data: bytes))
                }
                return marks
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            load {
                try result.get().map { url in
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return try Mark.importedImage(data: Data(contentsOf: url))
                }
            }
        }
    }

    private func load(_ operation: @escaping @Sendable () async throws -> [Mark]) {
        loading = true
        Task { @MainActor in
            defer { loading = false }
            do { insert(try await Task.detached(priority: .userInitiated, operation: operation).value) }
            catch {
                if (error as NSError).code != NSUserCancelledError { self.error = error.localizedDescription }
            }
        }
    }
}

struct ImageLayersPanel: View {
    @ObservedObject var document: Document
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                let images = document.marks.filter { $0.tool == .image }
                Section {
                    ForEach(images.reversed()) { mark in
                        let name = "Image \(mark.layer?.number ?? 1)"
                        Button {
                            document.tool = .select
                            document.selected = mark.id
                            dismiss()
                        } label: {
                            HStack(spacing: 14) {
                                if let preview = mark.layer?.image(id: mark.id) {
                                    Image(uiImage: preview).resizable().scaledToFit()
                                        .frame(width: 68, height: 52).background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                                }
                                Text(name).foregroundStyle(.primary)
                                Spacer()
                                if document.selected == mark.id { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(name)
                    }
                } footer: {
                    Text("Select an image to move it. Drag a corner to resize it or tap Crop to trim it.")
                }
                if let selected = document.selectedMark, selected.tool == .image {
                    Section {
                        Button("Bring to Front", systemImage: "square.3.layers.3d.top.filled") {
                            document.commit(document.marks.filter { $0.id != selected.id } + [selected])
                            dismiss()
                        }.disabled(document.marks.last?.id == selected.id)
                        Button("Send to Back", systemImage: "square.3.layers.3d.bottom.filled") {
                            document.commit([selected] + document.marks.filter { $0.id != selected.id })
                            dismiss()
                        }.disabled(document.marks.first?.id == selected.id)
                    }
                }
            }
            .navigationTitle("Image Layers").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ImageCropPanel: View {
    let mark: Mark
    let apply: (Mark) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var crop: CGRect
    @State private var dragStart: CGRect?

    init(mark: Mark, apply: @escaping (Mark) -> Void) {
        self.mark = mark
        self.apply = apply
        _crop = State(initialValue: mark.layer?.crop ?? ImageLayer.full)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                if let image = mark.layer?.image(id: mark.id) {
                    GeometryReader { proxy in
                        let scale = min(proxy.size.width / image.size.width, proxy.size.height / image.size.height)
                        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                        cropView(image: image, size: size)
                            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                    }
                    .padding(28)
                }
                Text("Drag the edges to crop or drag inside to reposition.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Reset") { crop = ImageLayer.full }.padding(.bottom)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Crop Image").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        if crop != mark.layer?.crop { apply(mark.croppedImage(to: crop)) }
                        dismiss()
                    }
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private func cropView(image: UIImage, size: CGSize) -> some View {
        let rect = crop.applying(CGAffineTransform(scaleX: size.width, y: size.height))
        let frame = CGRect(origin: .zero, size: size)
        return ZStack(alignment: .topLeading) {
            Image(uiImage: image).resizable().accessibilityIdentifier("cropSource")
            Path { path in
                path.addRect(frame)
                path.addRect(rect)
            }.fill(.black.opacity(0.6), style: FillStyle(eoFill: true))
            let grid = Path { path in
                path.addRect(rect)
                for part in [1.0/3, 2.0/3] as [CGFloat] {
                    path.move(to: CGPoint(x: rect.minX + part * rect.width, y: rect.minY))
                    path.addLine(to: CGPoint(x: rect.minX + part * rect.width, y: rect.maxY))
                    path.move(to: CGPoint(x: rect.minX, y: rect.minY + part * rect.height))
                    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + part * rect.height))
                }
            }
            grid.stroke(.black.opacity(0.32), lineWidth: 1.75)
            grid.stroke(.white.opacity(0.9), lineWidth: 0.75)
            Rectangle().stroke(.white, lineWidth: 2)
                .frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                .shadow(radius: 2)
            ForEach(0..<9, id: \.self) { i in
                if i != 4 {
                    Circle().fill(.white).overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                        .frame(width: 13, height: 13)
                        .position(x: rect.minX + CGFloat(i % 3) * rect.width / 2,
                                  y: rect.minY + CGFloat(i / 3) * rect.height / 2)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle().inset(by: -22))
        .gesture(DragGesture(minimumDistance: 0).onChanged { value in
            let initial = dragStart ?? crop
            dragStart = initial
            crop = Self.adjust(initial, size: size, start: value.startLocation, delta: value.translation)
        }.onEnded { _ in dragStart = nil })
    }

    static func adjust(_ initial: CGRect, size: CGSize, start: CGPoint, delta: CGSize) -> CGRect {
        func axis(_ low: CGFloat, _ high: CGFloat, _ p: CGFloat, _ length: CGFloat) -> Int {
            let threshold = min(22, (high-low)*length/3)
            if abs(p - low*length) <= threshold { return -1 }
            if abs(p - high*length) <= threshold { return 1 }
            return 0
        }
        let x = axis(initial.minX, initial.maxX, start.x, size.width)
        let y = axis(initial.minY, initial.maxY, start.y, size.height)
        let moving = x == 0 && y == 0
        let unit = CGPoint(x: start.x/size.width, y: start.y/size.height)
        guard initial.insetBy(dx: -22/size.width, dy: -22/size.height).contains(unit),
              !moving || initial.contains(unit) else { return initial }
        func range(_ low: CGFloat, _ high: CGFloat, _ side: Int, _ length: CGFloat, _ change: CGFloat) -> (CGFloat, CGFloat) {
            let d = change/length, minimum = min(high-low, 30/length)
            if moving {
                let shift = min(1-high, max(-low, d))
                return (low + shift, high + shift)
            }
            if side < 0 { return (min(high-minimum, max(0, low+d)), high) }
            if side > 0 { return (low, max(low+minimum, min(1, high+d))) }
            return (low, high)
        }
        let (left, right) = range(initial.minX, initial.maxX, x, size.width, delta.width)
        let (top, bottom) = range(initial.minY, initial.maxY, y, size.height, delta.height)
        return CGRect(x: left, y: top, width: right-left, height: bottom-top)
    }
}
