import AppKit
import XCTest
@testable import SnapNote

final class LoupeTests: XCTestCase {
    func testMovingLensBeyondTopLeftPreservesSourceAndUndo() throws {
        _ = NSApplication.shared
        let size = CGSize(width: 400, height: 220)
        let image = NSImage(size: size, flipped: true) { rect in
            NSColor.blue.setFill(); rect.fill()
            NSColor.red.setFill(); CGRect(x: 40, y: 30, width: 60, height: 48).fill()
            return true
        }
        let doc = Document()
        doc.load(image)
        doc.tool = .loupe
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 550),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        let canvas = AnnotationCanvas(document: doc)
        window.contentView = canvas
        func drag(_ from: CGPoint, _ to: CGPoint) {
            func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
                let viewPoint = CGPoint(x: canvas.imageRect.minX+point.x*canvas.zoom,
                                        y: canvas.imageRect.minY+point.y*canvas.zoom)
                return NSEvent.mouseEvent(with: type, location: canvas.convert(viewPoint, to: nil), modifierFlags: [],
                    timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            canvas.mouseDown(with: event(.leftMouseDown, from))
            canvas.mouseDragged(with: event(.leftMouseDragged, to))
            canvas.mouseUp(with: event(.leftMouseUp, to))
        }
        let detail = CGPoint(x: 70, y: 54)
        drag(detail, CGPoint(x: 240, y: 130))
        drag(CGPoint(x: 240, y: 130), CGPoint(x: -14, y: -16))
        let lens = try XCTUnwrap(doc.selectedMark)
        XCTAssertEqual(try XCTUnwrap(lens.loupe).source.x, detail.x, accuracy: 0.01)
        let center = try XCTUnwrap(lens.points.first)
        XCTAssertEqual(center.x, -14, accuracy: 0.01)
        let paper = doc.paperBounds
        XCTAssertLessThan(paper.minX, 0)
        XCTAssertLessThan(paper.minY, 0)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: Renderer.export(image: image, marks: doc.marks, blurb: "", scale: 2)))
        XCTAssertEqual(bitmap.pixelsWide, Int(paper.width*2))
        XCTAssertEqual(bitmap.pixelsHigh, Int(paper.height*2))
        func color(_ point: CGPoint) throws -> NSColor {
            try XCTUnwrap(bitmap.colorAt(x: Int((point.x-paper.minX)*2),
                                         y: Int((point.y-paper.minY)*2))?.usingColorSpace(.deviceRGB))
        }
        XCTAssertGreaterThan(try color(center).redComponent, 0.9)
        XCTAssertLessThan(try color(center).blueComponent, 0.1)
        XCTAssertGreaterThan(try color(CGPoint(x: 395, y: -10)).greenComponent, 0.95)
        doc.beginCrop()
        XCTAssertEqual(doc.cropRect, paper)
        doc.cropRect = paper.insetBy(dx: 3, dy: 2)
        try doc.applyCrop()
        XCTAssertEqual(doc.image?.size.width, paper.width-6)
        doc.undo()
        XCTAssertEqual(doc.paperBounds, paper)
        doc.undo()
        XCTAssertEqual(doc.paperBounds, CGRect(origin: .zero, size: size))
        doc.redo()
        XCTAssertEqual(doc.paperBounds, paper)
        doc.selected = lens.id
        doc.deleteSelected()
        XCTAssertEqual(doc.paperBounds, CGRect(origin: .zero, size: size))
    }
}
