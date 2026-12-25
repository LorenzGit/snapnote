import UIKit
import ImageIO

/// The draft stores each original separately. Crops are fractions of the oriented image.
struct ImageLayer: Codable {
    static let full = CGRect(x: 0, y: 0, width: 1, height: 1)
    var number = 1
    var crop = full
    var data: Data?
    private enum CodingKeys: String, CodingKey { case number, crop }

    private static let previews: NSCache<NSUUID, UIImage> = {
        let cache = NSCache<NSUUID, UIImage>()
        cache.totalCostLimit = 36 * 1024 * 1024
        return cache
    }()

    func image(id: UUID, outputPixels: CGFloat? = nil) -> UIImage? {
        if outputPixels == nil, let image = Self.previews.object(forKey: id as NSUUID) { return image }
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, ceil(outputPixels ?? 1440))
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        if outputPixels == nil {
            Self.previews.setObject(image, forKey: id as NSUUID, cost: cg.bytesPerRow * cg.height)
        }
        return image
    }
}

extension Mark {
    static func importedImage(data: Data) throws -> Mark {
        var mark = Mark(tool: .image, points: [], color: .clear, width: 0, layer: ImageLayer(data: data))
        guard let size = mark.layer?.image(id: mark.id)?.size else { throw MobileImage.Failure.unreadable }
        mark.points = [.zero, CGPoint(x: size.width, y: size.height)]
        return mark
    }

    private var uncroppedFrame: CGRect {
        guard let crop = layer?.crop, crop.width > 0, crop.height > 0 else { return .zero }
        let frame = bounds
        let w = frame.width / crop.width, h = frame.height / crop.height
        return CGRect(x: frame.minX - crop.minX*w, y: frame.minY - crop.minY*h, width: w, height: h)
    }

    func drawImageLayer(in context: CGContext, preview: Bool) {
        let full = uncroppedFrame
        guard !full.isEmpty else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.clip(to: bounds)
        let pixels = max(full.width, full.height) * hypot(context.ctm.a, context.ctm.b)
        autoreleasepool {
            layer?.image(id: id, outputPixels: preview ? nil : pixels)?.draw(in: full)
        }
    }

    func croppedImage(to crop: CGRect) -> Mark {
        let full = uncroppedFrame
        let clipped = crop.intersection(ImageLayer.full)
        guard !full.isEmpty, !clipped.isEmpty else { return self }
        var copy = self
        copy.layer?.crop = clipped
        copy.points = [CGPoint(x: full.minX + clipped.minX*full.width, y: full.minY + clipped.minY*full.height),
                       CGPoint(x: full.minX + clipped.maxX*full.width, y: full.minY + clipped.maxY*full.height)]
        return copy
    }

    var imageCorners: [CGPoint] {
        let r = bounds
        return [r.origin, CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
    }

    func scalingImage(corner: Int, delta: CGPoint, minimum: CGFloat) -> Mark {
        let corners = imageCorners
        let fixed = corners[(corner + 2) % 4]
        let dx = corners[corner].x - fixed.x, dy = corners[corner].y - fixed.y
        let length = hypot(dx, dy)
        guard length > 0 else { return self }
        // Project the drag onto the diagonal, preserving aspect ratio and the opposite corner.
        let factor = max(min(1, minimum / length), 1 + (dx*delta.x + dy*delta.y) / (length*length))
        let other = CGPoint(x: fixed.x + dx*factor, y: fixed.y + dy*factor)
        var copy = self
        copy.points = [CGPoint(x: min(fixed.x, other.x), y: min(fixed.y, other.y)),
                       CGPoint(x: max(fixed.x, other.x), y: max(fixed.y, other.y))]
        return copy
    }
}

extension Document {
    func insertImages(_ imports: [Mark]) {
        guard let image, !imports.isEmpty else { return }
        let size = image.size
        let highestNumber = marks.compactMap { $0.layer?.number }.max() ?? 0
        var updated = marks
        for (index, imported) in imports.enumerated() {
            var mark = imported
            let source = mark.bounds.size
            let number = highestNumber + index + 1
            mark.layer?.number = number
            let scale = 0.48 * min(size.width / source.width, size.height / source.height)
            let w = source.width * scale, h = source.height * scale
            let i = (number - 1) % 5
            let offset = CGFloat([0, 1, -1, 2, -2][i]) * 0.08
            let center = CGPoint(x: size.width * (0.5 + offset), y: size.height * (0.5 + offset))
            mark.points = [CGPoint(x: center.x - w/2, y: center.y - h/2),
                           CGPoint(x: center.x + w/2, y: center.y + h/2)]
            updated.append(mark)
        }
        commit(updated)
        tool = .select
        selected = updated.last?.id
    }
}
