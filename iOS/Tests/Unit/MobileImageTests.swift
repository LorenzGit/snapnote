import XCTest
import UIKit
import ImageIO
import UniformTypeIdentifiers
@testable import SnapNote

final class MobileImageTests: XCTestCase {
    func testSharedImagePreviewAndOriginalDraft() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let bounds = CGRect(x: 0, y: 0, width: 2800, height: 1400)
        let raw = UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            UIColor.red.setFill()
            context.fill(bounds)
        }
        let bytes = try XCTUnwrap(raw.pngData())
        for input in [try MobileImage(data: bytes), try MobileImage(image: raw)] {
            let draft = DraftSession()
            XCTAssertNil(draft.document.image)
            draft.open(input)
            let image = try XCTUnwrap(draft.document.image)
            XCTAssertEqual(image.cgImage?.width, 2800)
            XCTAssertEqual(image.size.width, 1000, accuracy: 0.01)
            let preview = try XCTUnwrap(draft.displayImage(for: image).cgImage)
            XCTAssertLessThanOrEqual(preview.width, 2048)
            XCTAssertEqual(preview.width, 2 * preview.height)
            try draft.save()
            let folder = try XCTUnwrap(draft.folder)
            defer { try? FileManager.default.removeItem(at: folder) }
            let reopened = try DraftSession(folder: folder)
            XCTAssertEqual(reopened.document.image?.cgImage?.width, 2800)
            XCTAssertEqual(reopened.document.pixelScale, draft.document.pixelScale)
        }
        XCTAssertThrowsError(try MobileImage(data: Data()))
    }

    func testShadowFallsBelowTheShapeAtEachExportScale() throws {
        let size = CGSize(width: 100, height: 80)
        let bounds = CGRect(origin: .zero, size: size)
        let image = UIGraphicsImageRenderer(size: size).image { renderer in
            UIColor.white.setFill()
            renderer.fill(bounds)
        }
        let box = Mark(tool: .rectangle, points: [CGPoint(x: 20, y: 20), CGPoint(x: 80, y: 60)], color: .red, width: 4)
        for scale: CGFloat in [1, 2, 3] {
            let result = try Renderer.render(image: image, marks: [box], rect: bounds, scale: scale)
            let cg = try XCTUnwrap(result.cgImage)
            func luminance(at y: CGFloat) throws -> UInt8 {
                let sample = try XCTUnwrap(cg.cropping(to: CGRect(x: 50*scale, y: y*scale, width: 1, height: 1)))
                var value: UInt8 = 0
                let context = try XCTUnwrap(CGContext(data: &value, width: 1, height: 1, bitsPerComponent: 8,
                                                      bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
                context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                return value
            }
            let shadow = try luminance(at: 64)
            XCTAssertLessThan(Int(shadow) + 10, Int(try luminance(at: 16)), "Export scale " + String(describing: scale))
            XCTAssertGreaterThan(shadow, 140)
        }
    }

    func testOffImageLensDraftAndExport() throws {
        let size = CGSize(width: 160, height: 100)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let source = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            UIColor.blue.setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
            UIColor.red.setFill()
            renderer.fill(CGRect(x: 20, y: 12, width: 40, height: 30))
        }
        let session = try DraftSession(data: XCTUnwrap(source.pngData()))
        let doc = session.document
        let center = CGPoint(x: 190, y: 126)
        var mark = doc.makeLoupe(at: CGPoint(x: 40, y: 27))
        mark.points = [center]
        mark.loupe?.shape = .rectangle
        mark.loupe?.zoom = 3
        mark.loupe?.showsArrow = true
        mark.text = "Detail"
        mark.fontSize = 20
        mark.textBackground = true
        doc.commit([mark])
        try session.save()
        let folder = try XCTUnwrap(session.folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let reopened = try DraftSession(folder: folder).document
        XCTAssertEqual(reopened.marks.first?.loupe, mark.loupe)
        XCTAssertEqual(reopened.marks.first?.points, [center])
        XCTAssertEqual(reopened.marks.first?.sourceArrow?.end, CGPoint(x: 40, y: 27))
        XCTAssertEqual(reopened.marks.first?.text, "Detail")
        XCTAssertEqual(reopened.marks.first?.fontSize, 20)
        XCTAssertEqual(reopened.marks.first?.textBackground, true)
        let paper = reopened.paperBounds
        XCTAssertGreaterThan(paper.width, size.width)
        XCTAssertGreaterThan(paper.height, size.height)
        let output = try Renderer.render(image: source, marks: reopened.marks, scale: 1, note: "Look here")
        let cg = try XCTUnwrap(output.cgImage)
        XCTAssertEqual(cg.width, Int(paper.width))
        XCTAssertGreaterThan(cg.height, Int(paper.height))
        func pixel(_ p: CGPoint, in image: CGImage) throws -> [UInt8] {
            let sample = try XCTUnwrap(image.cropping(to: CGRect(origin: p, size: CGSize(width: 1, height: 1))))
            var bytes = [UInt8](repeating: 0, count: 4)
            try bytes.withUnsafeMutableBytes { buffer in
                let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                    bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            return bytes
        }
        XCTAssertEqual(try pixel(center, in: cg), [255,0,0,255])
        XCTAssertEqual(try pixel(CGPoint(x: 190, y: 5), in: cg), [255,255,255,255])
        // The same corner is magnified by the rectangular lens and outside the circular lens.
        let corner = CGPoint(x: center.x+16, y: center.y+9)
        XCTAssertEqual(try pixel(corner, in: cg), [255,0,0,255])
        mark.loupe?.shape = .circle
        let circle = try Renderer.render(image: source, marks: [mark], scale: 1)
        XCTAssertGreaterThan(try pixel(corner, in: XCTUnwrap(circle.cgImage))[1], 150)
    }

    func testOrientedImageDraftAndFullResolutionExport() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let raw = UIGraphicsImageRenderer(size: CGSize(width: 1211, height: 509), format: format).image { renderer in
            UIColor.red.setFill()
            renderer.fill(CGRect(x: 0, y: 0, width: 1211, height: 509))
        }
        let bytes = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(raw.cgImage), [kCGImagePropertyOrientation: 6] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let draft = try DraftSession(data: bytes as Data)
        let doc = draft.document
        let image = try XCTUnwrap(doc.image)
        XCTAssertEqual(image.size.height*image.scale, 1211, accuracy: 0.01)
        XCTAssertEqual(image.size.width*image.scale, 509, accuracy: 0.01)
        let arrow = Mark(tool: .arrow, points: [CGPoint(x: 40, y: 60), CGPoint(x: 90, y: 120)], color: .blue,
                         width: 7, text: "Move\nhere", fontSize: 16, bend: 0.25, textBackground: true)
        doc.commit([arrow])
        doc.blurb = "Below the image"
        try draft.save()
        let folder = try XCTUnwrap(draft.folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let opened = try DraftSession(folder: folder).document
        XCTAssertEqual(opened.marks.first?.id, arrow.id)
        XCTAssertEqual(opened.marks.first?.text, arrow.text)
        XCTAssertEqual(opened.marks.first?.bend, 0.25)
        XCTAssertEqual(opened.marks.first?.textBackground, true)
        XCTAssertEqual(opened.blurb, doc.blurb)
        let source = try XCTUnwrap(opened.image)
        let bounds = CGRect(origin: .zero, size: source.size)
        let exported = try Renderer.render(image: source, marks: opened.marks, rect: bounds, scale: source.scale)
        XCTAssertEqual(exported.cgImage?.width, 509)
        XCTAssertEqual(exported.cgImage?.height, 1211)
        let footer = try Renderer.render(image: source, marks: opened.marks, rect: bounds, scale: source.scale, note: opened.blurb)
        XCTAssertEqual(footer.cgImage?.width, 509)
        XCTAssertGreaterThan(try XCTUnwrap(footer.cgImage?.height), 1211)
        opened.beginCrop()
        opened.cropRect = bounds.insetBy(dx: -10, dy: -12)
        try opened.applyCrop()
        XCTAssertEqual(opened.marks.count, 0)
        XCTAssertGreaterThan(try XCTUnwrap(opened.image?.cgImage?.width), 509)
        opened.undo()
        XCTAssertEqual(opened.marks.first?.id, arrow.id)
    }
}
