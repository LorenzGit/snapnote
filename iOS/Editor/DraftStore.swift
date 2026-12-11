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
    private var savedImage: UIImage?
    private var imageFile: String?
    private var sourceData: Data?
    private weak var previewSource: UIImage?
    private var preview: UIImage?

    func displayImage(for source: UIImage) -> UIImage {
        if source === previewSource, let preview { return preview }
        return source
    }

    private func preparePreview(data: Data, image: UIImage) {
        guard max(image.size.width, image.size.height) * image.scale > 2048,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 2048]
        if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            previewSource = image
            preview = UIImage(cgImage: cg)
        }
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

    init(data: Data) throws {
        let image = try MobileImage.load(data)
        preparePreview(data: data, image: image)
        sourceData = data
        savedImage = image
        document.load(image)
    }

    init(folder: URL) throws {
        let record = try JSONDecoder().decode(DraftRecord.self, from: Data(contentsOf: folder.appendingPathComponent("draft.json")))
        let url = folder.appendingPathComponent(record.imageFile)
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        guard let loaded = UIImage(data: bytes), let cg = loaded.cgImage else { throw MobileImage.Failure.unreadable }
        let image = UIImage(cgImage: cg, scale: record.scale, orientation: loaded.imageOrientation)
        preparePreview(data: bytes, image: image)
        self.folder = folder
        savedImage = image
        imageFile = record.imageFile
        document.load(image)
        document.marks = record.marks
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
        let record = DraftRecord(imageFile: filename, scale: image.scale, marks: document.marks, note: document.blurb)
        try JSONEncoder().encode(record).write(to: destination.appendingPathComponent("draft.json"), options: .atomic)
        self.folder = destination
        imageFile = filename
        savedImage = image
        sourceData = nil
        if let previous, previous != filename { try? FileManager.default.removeItem(at: destination.appendingPathComponent(previous)) }
        let previewScale = min(1, 320 / max(image.size.width, image.size.height))
        let preview = try? Renderer.render(image: image, marks: document.marks, rect: CGRect(origin: .zero, size: image.size), scale: previewScale, note: document.blurb, raster: displayImage(for: image))
        try? preview?.jpegData(compressionQuality: 0.8)?.write(to: destination.appendingPathComponent("preview.jpg"), options: .atomic)
    }
}
