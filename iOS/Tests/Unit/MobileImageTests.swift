import XCTest
import UIKit
import ImageIO
import UniformTypeIdentifiers
@testable import SnapNote

final class MobileImageTests: XCTestCase {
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
