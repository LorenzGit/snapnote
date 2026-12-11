import UIKit
import ImageIO
import os

@propertyWrapper
struct CodableInk: Codable {
    var wrappedValue: UIColor
    init(wrappedValue: UIColor) { self.wrappedValue = wrappedValue }

    init(from decoder: Decoder) throws {
        var values = try decoder.unkeyedContainer()
        wrappedValue = try UIColor(red: values.decode(CGFloat.self), green: values.decode(CGFloat.self),
                                   blue: values.decode(CGFloat.self), alpha: values.decode(CGFloat.self))
    }

    func encode(to encoder: Encoder) throws {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        wrappedValue.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).getRed(&r, green: &g, blue: &b, alpha: &a)
        var values = encoder.unkeyedContainer()
        for channel in [r, g, b, a] { try values.encode(channel) }
    }
}

enum MobileImage {
    enum Failure: LocalizedError {
        case unreadable, tooLarge, storage
        var errorDescription: String? {
            switch self {
            case .unreadable: return "SnapNote couldn’t read this image. Try sharing a JPEG, HEIC, or PNG."
            case .tooLarge: return "This image is too large to edit here. Try a smaller image."
            case .storage: return "SnapNote couldn’t access its shared drafts."
            }
        }
    }

    static func load(_ data: Data) throws -> UIImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = properties[kCGImagePropertyPixelWidth] as? Int,
              let h = properties[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { throw Failure.unreadable }
        guard Double(w) * Double(h) <= 64_000_000 else { throw Failure.tooLarge }
        guard let decoded = UIImage(data: data), let cg = decoded.cgImage else { throw Failure.unreadable }
        // A consistent logical size keeps ink legible on phone photos. The backing pixels are untouched.
        let scale = max(1, CGFloat(max(w, h)) / 1000)
        return UIImage(cgImage: cg, scale: scale, orientation: decoded.imageOrientation)
    }
}

// The canvas, draft thumbnail and exported PNG all lay out the same white paper footer.
struct ImageFooter {
    let bounds: CGRect
    private let text: NSAttributedString
    private let textBounds: CGRect

    init?(note: String, imageSize: CGSize) {
        guard !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, imageSize.width > 0 else { return nil }
        let width = imageSize.width
        let fontSize = max(12.6, width * 0.031)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = fontSize * 0.18
        text = NSAttributedString(string: note, attributes: [
            .font: UIFont.systemFont(ofSize: fontSize), .foregroundColor: UIColor(white: 0.13, alpha: 1),
            .paragraphStyle: paragraph
        ])
        let inset = min(width * 0.04, fontSize)
        let textWidth = max(1, width - 2 * inset)
        let measured = text.boundingRect(with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
                                         options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let top = imageSize.height
        let padding = ceil(fontSize * 0.75)
        textBounds = CGRect(x: inset, y: top + padding, width: textWidth, height: ceil(measured.height))
        bounds = CGRect(x: 0, y: top, width: width, height: textBounds.height + 2 * padding)
    }

    func draw(in cg: CGContext) {
        cg.setFillColor(UIColor.white.cgColor)
        cg.fill(bounds)
        text.draw(with: textBounds, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
    }
}

extension Renderer {
    private enum Failure: LocalizedError {
        case lowMemory
        var errorDescription: String? { "There isn’t enough memory for this full-resolution image. Save the draft with Done and try again in SnapNote." }
    }

    static func render(image: UIImage, marks: [Mark], rect: CGRect, scale: CGFloat, note: String = "", raster: UIImage? = nil) throws -> UIImage {
        let footer = ImageFooter(note: note, imageSize: rect.size)
        let size = CGSize(width: rect.width, height: rect.height + (footer?.bounds.height ?? 0))
        guard size.width > 0, size.height > 0, size.width * size.height * scale * scale <= 64_000_000 else {
            throw ExportError.tooLarge
        }
        // The host may give its share extension much less memory than the full app.
        // Budget for drawing the source, the destination bitmap, and PNG encoding.
        let pixels = size.width * size.height * scale * scale
        let available = os_proc_available_memory()
        if pixels > 4_000_000, available > 0, pixels * 14 > CGFloat(available) {
            throw Failure.lowMemory
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let cg = renderer.cgContext
            UIColor.black.setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            cg.saveGState()
            cg.clip(to: CGRect(origin: .zero, size: rect.size))
            cg.translateBy(x: -rect.minX, y: -rect.minY)
            let bounds = CGRect(origin: .zero, size: image.size)
            cg.clip(to: bounds)
            UIColor.white.setFill()
            cg.fill(bounds)
            (raster ?? image).draw(in: bounds)
            marks.forEach { draw($0, imageSize: image.size) }
            cg.restoreGState()
            footer?.draw(in: cg)
        }
    }

    static func crop(image: UIImage, marks: [Mark], rect: CGRect, scale: CGFloat) throws -> UIImage {
        try render(image: image, marks: marks, rect: rect, scale: scale)
    }
}
