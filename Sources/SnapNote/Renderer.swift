#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Both the editor and PNG export draw in image points, with a top-left origin.
enum Renderer {
    static func paperBounds(imageSize: CGSize, marks: [Mark]) -> CGRect {
        let original = CGRect(origin: .zero, size: imageSize)
        return marks.reduce(original) { paper, mark in
            guard !mark.points.isEmpty else { return paper }
            let ink: CGRect
            let padding = mark.width / 2 + 5 // Stroke radius and soft shadow.
            switch mark.tool {
            #if os(iOS)
            case .image: ink = mark.bounds
            #endif
            case .select: return paper
            case .loupe:
                guard let layout = LoupeGeometry(mark, imageSize: imageSize) else { return paper }
                ink = layout.bounds.insetBy(dx: -5, dy: -5)
            case .text:
                guard !mark.text.isEmpty else { return paper }
                ink = mark.bounds
            case .arrow:
                guard let arrow = ArrowGeometry(mark, imageSize: imageSize) else { return paper }
                ink = arrow.bounds.insetBy(dx: -5, dy: -5)
            case .guide:
                guard let guide = GuideGeometry(mark, imageSize: imageSize) else { return paper }
                // A guide spans the photo. Only its cross-axis position extends the paper.
                let strip = guide.vertical
                    ? CGRect(x: guide.position-padding, y: 0, width: 2*padding, height: imageSize.height)
                    : CGRect(x: 0, y: guide.position-padding, width: imageSize.width, height: 2*padding)
                ink = mark.showsPercentage ? strip.union(guide.labelRect) : strip
            case .pen, .rectangle, .ellipse:
                ink = mark.pointBounds.insetBy(dx: -padding, dy: -padding)
            }
            return paper.union(ink.integral)
        }
    }

    static func drawArtwork(image: DrawingImage, marks: [Mark], shadowScaleY: CGFloat = 1, raster: DrawingImage? = nil, paperBounds: CGRect? = nil) {
        guard let context = currentContext else { return }
        let original = CGRect(origin: .zero, size: image.size)
        context.saveGState()
        defer { context.restoreGState() }
        let paper = paperBounds ?? Renderer.paperBounds(imageSize: image.size, marks: marks)
        context.clip(to: paper)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(paper)
        drawImage(raster ?? image, in: original)
        for mark in marks {
            draw(mark, imageSize: image.size, shadowScaleY: shadowScaleY, source: image, preview: raster != nil)
        }
    }

    private static func drawImage(_ image: DrawingImage, in rect: CGRect) {
        #if os(iOS)
        image.draw(in: rect)
        #else
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        #endif
    }

    static func draw(_ mark: Mark, imageSize: CGSize? = nil, shadowScaleY: CGFloat = 1, source: DrawingImage? = nil, preview: Bool = false) {
        guard let start = mark.points.first, let context = currentContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        if mark.tool != .text && mark.tool != .select {
            // Quartz measures shadows in base space. Views use a downward Y axis, while
            // the Mac export bitmap is explicitly flipped before drawing.
            context.setShadow(offset: CGSize(width: 0, height: 2 * shadowScaleY), blur: 3 * abs(shadowScaleY),
                              color: CGColor(gray: 0, alpha: 0.4))
        }
        mark.color.setStroke()
        mark.color.setFill()
        let path = DrawingPath()
        path.lineWidth = mark.width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        switch mark.tool {
        case .loupe:
            guard let lens = mark.loupe, let source, let layout = LoupeGeometry(mark, imageSize: imageSize) else { return }
            let frame = layout.frame
            let path = lens.path(in: frame)
            context.beginTransparencyLayer(in: layout.bounds.insetBy(dx: -2, dy: -2), auxiliaryInfo: nil)
            layout.arrow?.shaft.stroke()
            layout.arrow?.head.fill()
            context.saveGState()
            context.addPath(path)
            context.clip()
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(frame)
            context.interpolationQuality = .high
            let sampled = CGRect(x: start.x-lens.source.x*lens.zoom, y: start.y-lens.source.y*lens.zoom,
                                 width: source.size.width*lens.zoom, height: source.size.height*lens.zoom)
            drawImage(source, in: sampled)
            context.restoreGState()
            context.setLineWidth(mark.width)
            context.addPath(path)
            context.strokePath()
            drawLabel(mark, in: context, bounds: layout.labelBounds, rect: layout.labelRect,
                      scale: layout.labelScale, font: layout.labelFont)
            context.endTransparencyLayer()
        case .pen:
            path.move(to: start)
            if mark.points.count == 1 {
                DrawingPath(ovalIn: CGRect(x: start.x - mark.width/2, y: start.y - mark.width/2, width: mark.width, height: mark.width)).fill()
            }
            for p in mark.points.dropFirst() { path.line(to: p) }
            path.stroke()
        case .arrow:
            guard let arrow = ArrowGeometry(mark, imageSize: imageSize) else { return }
            // The shaft, head and label cast a single shadow, including where their edges meet.
            context.beginTransparencyLayer(in: arrow.bounds.insetBy(dx: -2, dy: -2), auxiliaryInfo: nil)
            defer { context.endTransparencyLayer() }
            arrow.shaft.stroke()
            arrow.head.fill()
            drawLabel(mark, in: context, bounds: arrow.labelBounds, rect: arrow.labelRect,
                      scale: arrow.labelScale, font: arrow.labelFont)
        case .rectangle, .ellipse:
            guard let end = mark.points.last else { return }
            let rect = CGRect(x: min(start.x,end.x), y: min(start.y,end.y), width: abs(end.x-start.x), height: abs(end.y-start.y))
            let outline = mark.tool == .ellipse ? DrawingPath(ovalIn: rect) : DrawingPath(rect: rect)
            outline.withWidth(mark.width).stroke()
        case .text:
            if mark.textBackground && !mark.text.isEmpty { drawTextBackground(in: mark.bounds) }
            (mark.text as NSString).draw(at: CGPoint(x: start.x + 6, y: start.y + 4), withAttributes: [
                .font: DrawingFont.systemFont(ofSize: mark.fontSize, weight: .semibold), .foregroundColor: mark.textColor
            ])
        case .guide:
            guard let imageSize, let guide = GuideGeometry(mark, imageSize: imageSize) else { return }
            path.move(to: guide.start); path.line(to: guide.end)
            path.setLineDash([0.01, max(4, mark.width * 2.5)], count: 2, phase: 0)
            path.stroke()
            if mark.showsPercentage {
                context.saveGState()
                context.translateBy(x: guide.labelRect.minX, y: guide.labelRect.minY)
                context.scaleBy(x: guide.labelScale, y: guide.labelScale)
                (guide.label as NSString).draw(at: .zero, withAttributes: [.font: guide.labelFont, .foregroundColor: mark.color])
                context.restoreGState()
            }
        #if os(iOS)
        case .image: mark.drawImageLayer(in: context, preview: preview)
        #endif
        case .select: break
        }
    }

    private static var currentContext: CGContext? {
        #if os(iOS)
        return UIGraphicsGetCurrentContext()
        #else
        return NSGraphicsContext.current?.cgContext
        #endif
    }

    private static func drawLabel(_ mark: Mark, in context: CGContext, bounds: CGRect, rect: CGRect,
                                  scale: CGFloat, font: DrawingFont) {
        guard !mark.text.isEmpty else { return }
        context.saveGState()
        defer { context.restoreGState() }
        if mark.textBackground { drawTextBackground(in: bounds) }
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: scale, y: scale)
        (mark.text as NSString).draw(at: .zero, withAttributes: [.font: font, .foregroundColor: mark.textColor])
    }

    private static func drawTextBackground(in rect: CGRect) {
        InkColor.black.setFill()
        #if os(iOS)
        DrawingPath(roundedRect: rect, cornerRadius: 3).fill()
        #else
        DrawingPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
        #endif
    }

    static func footerInset(width: CGFloat) -> CGFloat { min(20, width * 0.05) }

    static func footerHeight(blurb: String, width: CGFloat) -> CGFloat {
        guard !blurb.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return 0 }
        let rect = (blurb as NSString).boundingRect(with: CGSize(width: max(1, width - 2 * footerInset(width: width)), height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: footerAttributes, context: nil)
        return ceil(rect.height) + 40
    }

    static var footerAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = 4
        return [.font: DrawingFont.systemFont(ofSize: 12.6), .foregroundColor: InkColor(white: 0.13, alpha: 1), .paragraphStyle: paragraph]
    }

    #if os(macOS)
    static func export(image: NSImage, marks: [Mark], blurb: String, scale: CGFloat) throws -> Data {
        // A footer adds height only; it must never pad or shift the screenshot.
        let paper = Renderer.paperBounds(imageSize: image.size, marks: marks)
        let width = paper.width
        let footer = footerHeight(blurb: blurb, width: width)
        let size = CGSize(width: width, height: paper.height + footer)
        let scale = max(1, scale)
        let pw = ceil(size.width * scale), ph = ceil(size.height * scale)
        guard pw > 0, ph > 0, pw * ph <= 120_000_000,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(pw), pixelsHigh: Int(ph), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else {
            throw ExportError.tooLarge
        }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let cg = graphics.cgContext
        cg.translateBy(x: 0, y: CGFloat(ph)); cg.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        InkColor.white.setFill(); CGRect(origin: .zero, size: size).fill()
        cg.saveGState()
        cg.translateBy(x: -paper.minX, y: -paper.minY)
        drawArtwork(image: image, marks: marks, shadowScaleY: -scale, paperBounds: paper)
        cg.restoreGState()
        if footer > 0 {
            InkColor(calibratedWhite: 0.97, alpha: 1).setFill()
            CGRect(x: 0, y: paper.height, width: width, height: footer).fill()
            InkColor(calibratedWhite: 0.88, alpha: 1).setFill()
            CGRect(x: 0, y: paper.height, width: width, height: 1).fill()
            let inset = footerInset(width: width)
            (blurb as NSString).draw(in: CGRect(x: inset, y: paper.height + 20, width: max(1, width-2*inset), height: footer-40), withAttributes: footerAttributes)
        }
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw ExportError.encoding }
        return data
    }

    static func crop(image: NSImage, marks: [Mark], rect: CGRect, scale: CGFloat) throws -> NSImage {
        let pw = ceil(rect.width*scale), ph = ceil(rect.height*scale)
        guard rect.minX.isFinite, rect.minY.isFinite, scale.isFinite, scale >= 1,
              pw.isFinite, ph.isFinite, pw > 0, ph > 0, pw*ph <= 120_000_000,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(pw), pixelsHigh: Int(ph), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { throw ExportError.tooLarge }
        // Flatten against the current image bounds before cropping. Removed pixels
        // and off-image marks cannot reappear in a later extension.
        let data = try export(image: image, marks: marks, blurb: "", scale: scale)
        guard let source = NSImage(data: data) else { throw ExportError.encoding }
        let paper = Renderer.paperBounds(imageSize: image.size, marks: marks)
        source.size = paper.size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let cg = graphics.cgContext
        cg.translateBy(x: 0, y: ph); cg.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        InkColor.black.setFill(); CGRect(origin: .zero, size: rect.size).fill()
        source.draw(in: paper.offsetBy(dx: -rect.minX, dy: -rect.minY), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
        let result = NSImage(size: rect.size)
        bitmap.size = rect.size; result.addRepresentation(bitmap)
        return result
    }

    #endif

    enum ExportError: LocalizedError {
        case tooLarge, encoding
        var errorDescription: String? { self == .tooLarge ? "This image is too large to export. Try a smaller capture or shorter note." : "The PNG could not be encoded." }
    }
}
private extension DrawingPath {
    func withWidth(_ width: CGFloat) -> DrawingPath { lineWidth = width; return self }
}
