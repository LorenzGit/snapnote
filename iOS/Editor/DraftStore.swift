import UIKit
import ImageIO

struct DraftRecord: Codable {
    var imageFile: String
    var scale: CGFloat
    var marks: [Mark]
    var note: String
}

struct DraftItem: Identifiable {
    let id: URL
    let modified: Date
    var thumbnail: UIImage? { UIImage(contentsOfFile: id.appendingPathComponent("preview.jpg").path) }
}

// Each share creates a separate draft. Publish its manifest last so readers always see a complete edit.
final class DraftSession: ObservableObject {
    let document = Document()
    private(set) var folder: URL?
    private var savedLayers = Set<UUID>()
    private var savedImage: UIImage?
    private var imageFile: String?
    private var sourceData: Data?
    private weak var previewSource: UIImage?
    private var preview: UIImage?

    private func layerURL(_ id: UUID, in folder: URL) -> URL {
        folder.appendingPathComponent(id.uuidString + ".layer")
    }

    func displayImage(for source: UIImage) -> UIImage {
        if source === previewSource, let preview { return preview }
        return source
    }

    static func directory() throws -> URL {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.local.snapnote.ios") else {
            throw MobileImage.Failure.storage
        }
        let url = container.appendingPathComponent("Drafts", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func items() throws -> [DraftItem] {
        let folders = try FileManager.default.contentsOfDirectory(at: directory(), includingPropertiesForKeys: nil)
        return folders.compactMap { folder in
            let file = folder.appendingPathComponent("draft.json")
            guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
            return DraftItem(id: folder, modified: date)
        }.sorted { $0.modified > $1.modified }
    }

    // The extension can lay out its toolbar while the provider prepares the image.
    init() {}

    convenience init(data: Data) throws {
        self.init()
        open(try MobileImage(data: data))
    }

    func open(_ input: MobileImage) {
        sourceData = input.data
        savedImage = input.image
        previewSource = input.image
        preview = input.preview
        document.load(input.image)
    }

    init(folder: URL) throws {
        let record = try JSONDecoder().decode(DraftRecord.self, from: Data(contentsOf: folder.appendingPathComponent("draft.json")))
        let url = folder.appendingPathComponent(record.imageFile)
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        guard let loaded = UIImage(data: bytes), let cg = loaded.cgImage else { throw MobileImage.Failure.unreadable }
        let image = UIImage(cgImage: cg, scale: record.scale, orientation: loaded.imageOrientation)
        previewSource = image
        preview = MobileImage.makePreview(source: CGImageSourceCreateWithData(bytes as CFData, nil), image: image)
        self.folder = folder
        savedImage = image
        imageFile = record.imageFile
        document.load(image)
        var marks = record.marks
        for index in marks.indices where marks[index].tool == .image {
            let id = marks[index].id
            guard let crop = marks[index].layer?.crop, !crop.isEmpty, ImageLayer.full.contains(crop) else {
                throw MobileImage.Failure.unreadable
            }
            let data = try Data(contentsOf: layerURL(id, in: folder), options: .mappedIfSafe)
            marks[index].layer?.data = data
            savedLayers.insert(id)
        }
        document.marks = marks
        document.blurb = record.note
    }

    func save() throws {
        guard let image = document.image else { throw MobileImage.Failure.unreadable }
        let root = try Self.directory()
        let destination = folder ?? root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let previous = imageFile
        var filename = previous
        if image !== savedImage || filename == nil {
            let data = image === savedImage ? sourceData : nil
            guard let bytes = data ?? image.pngData() else { throw Renderer.ExportError.encoding }
            let name = UUID().uuidString + ".image"
            try bytes.write(to: destination.appendingPathComponent(name), options: .atomic)
            filename = name
        }
        guard let filename else { throw MobileImage.Failure.storage }
        var layers = Set<UUID>()
        for mark in document.marks where mark.tool == .image {
            guard let data = mark.layer?.data else { throw MobileImage.Failure.unreadable }
            layers.insert(mark.id)
            if !savedLayers.contains(mark.id) {
                try data.write(to: layerURL(mark.id, in: destination), options: .atomic)
            }
        }
        let record = DraftRecord(imageFile: filename, scale: image.scale, marks: document.marks, note: document.blurb)
        try JSONEncoder().encode(record).write(to: destination.appendingPathComponent("draft.json"), options: .atomic)
        for id in savedLayers.subtracting(layers) {
            try? FileManager.default.removeItem(at: layerURL(id, in: destination))
        }
        savedLayers = layers
        self.folder = destination
        imageFile = filename
        savedImage = image
        sourceData = nil
        if let previous, previous != filename { try? FileManager.default.removeItem(at: destination.appendingPathComponent(previous)) }
        let paper = document.paperBounds
        let previewScale = min(1, 320 / max(paper.width, paper.height))
        let preview = try? Renderer.render(image: image, marks: document.marks, scale: previewScale, note: document.blurb, raster: displayImage(for: image))
        try? preview?.jpegData(compressionQuality: 0.8)?.write(to: destination.appendingPathComponent("preview.jpg"), options: .atomic)
    }
}
