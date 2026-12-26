import AppKit
import XCTest
@testable import SnapNote

final class LoupeTests: XCTestCase {
    func testMagnificationChoicesAndDefault() {
        XCTAssertEqual(Loupe.zoomLevels, [4, 6, 8, 10])
        for saved: CGFloat in [0, 1.5, 2, 3] {
            XCTAssertEqual(Loupe.preferredZoom(saved), 6)
        }
        for zoom in Loupe.zoomLevels {
            XCTAssertEqual(Loupe.preferredZoom(zoom), zoom)
            let lens = Loupe(source: .zero, diameter: 120, shape: .circle, zoom: zoom)
            XCTAssertEqual(lens.sourceFrame.width, 120 / zoom, accuracy: 0.001)
        }
    }

    func testSourceArrowAndLabelExport() throws {
        _ = NSApplication.shared
        let image = NSImage(size: CGSize(width: 400, height: 240), flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor.blue.setFill()
            CGRect(x: 50, y: 110, width: 20, height: 20).fill()
            return true
        }
        let doc = Document()
        doc.load(image)
        doc.tool = .loupe
        let source = CGPoint(x: 60, y: 120)
        let center = CGPoint(x: 260, y: 120)
        var mark = doc.makeLoupe(at: source)
        mark.loupe?.showsArrow = true
        mark.color = .red
        XCTAssertNil(mark.sourceArrow)
        mark.points = [center]
        for shape in LoupeShape.allCases {
            mark.loupe?.shape = shape
            let arrow = try XCTUnwrap(mark.sourceArrow)
            XCTAssertEqual(arrow.start.x, mark.bounds.minX, accuracy: 0.01)
            XCTAssertEqual(arrow.end, source)
            XCTAssertEqual(mark.lensHandle(at: source, tolerance: 8, selected: false), .source)
        }
        doc.commit([mark])
        doc.selected = mark.id
        doc.setLabel("A detail")
        doc.setLabelSize(24)
        XCTAssertTrue(doc.activeLabelBackground)
        XCTAssertEqual(doc.arrowLabel, "")
        XCTAssertTrue(doc.arrowTextBackground)
        XCTAssertEqual(doc.makeLoupe(at: source).text, "A detail")
        let labeled = try XCTUnwrap(doc.selectedMark)
        let layout = try XCTUnwrap(LoupeGeometry(labeled, imageSize: image.size))
        let label = CGPoint(x: layout.labelBounds.minX + 2, y: layout.labelBounds.midY)
        XCTAssertTrue(labeled.hitsLoupe(label, imageSize: image.size, tolerance: 8))
        XCTAssertFalse(layout.labelBounds.intersects(labeled.bounds))
        func pixel(_ point: CGPoint, on mark: Mark) throws -> NSColor {
            let data = try Renderer.export(image: image, marks: [mark], blurb: "", scale: 1)
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: data))
            return try XCTUnwrap(bitmap.colorAt(x: Int(point.x), y: Int(point.y))?.usingColorSpace(.deviceRGB))
        }
        XCTAssertLessThan(try pixel(label, on: labeled).redComponent, 0.1)
        let shaft = CGPoint(x: 150, y: 120)
        XCTAssertLessThan(try pixel(shaft, on: labeled).greenComponent, 0.25)
        XCTAssertLessThan(try pixel(center, on: labeled).redComponent, 0.1)
        let moved = labeled.draggingLensHandle(.source, from: source, to: CGPoint(x: 100, y: 120), imageSize: image.size)
        XCTAssertEqual(moved.points, [center])
        XCTAssertEqual(moved.sourceArrow?.end, CGPoint(x: 100, y: 120))
        XCTAssertGreaterThan(try pixel(center, on: moved).redComponent, 0.9)
        doc.setLabelBackground(false)
        XCTAssertTrue(doc.arrowTextBackground)
        var plain = doc.marks[0]
        XCTAssertFalse(plain.textBackground)
        plain.loupe?.showsArrow = false
        XCTAssertNil(plain.sourceArrow)
        XCTAssertEqual(plain.lensHandle(at: source, tolerance: 8), .source)
        XCTAssertGreaterThan(try pixel(shaft, on: plain).greenComponent, 0.9)
        XCTAssertGreaterThan(try pixel(label, on: plain).redComponent, 0.9)
        doc.undo()
        XCTAssertTrue(doc.marks[0].textBackground)
    }

    func testSmallLensRetainsMoveTargetAndCaptionClearsSource() throws {
        let center = CGPoint(x: 200, y: 200)
        let lens = Loupe(source: CGPoint(x: 80, y: 201), diameter: 30, shape: .circle, zoom: 2)
        var mark = Mark(tool: .loupe, points: [center], color: .red, width: 4, text: "Detail", loupe: lens)
        XCTAssertNil(mark.lensHandle(at: center, tolerance: 21))
        let size = CGSize(width: 400, height: 400)
        let above = try XCTUnwrap(LoupeGeometry(mark, imageSize: size)).labelBounds
        XCTAssertLessThan(above.maxY, mark.bounds.minY)
        mark.loupe?.source.y = 199
        XCTAssertEqual(try XCTUnwrap(LoupeGeometry(mark, imageSize: size)).labelBounds, above)
        mark.loupe?.source = CGPoint(x: center.x, y: 20)
        let below = try XCTUnwrap(LoupeGeometry(mark, imageSize: size)).labelBounds
        XCTAssertGreaterThan(below.minY, mark.bounds.maxY)
    }

    func testLegacyLoupeKeepsArrowHidden() throws {
        let legacy = #"{"source":[10,20],"diameter":100,"shape":"Circle","zoom":2}"#
        let lens = try JSONDecoder().decode(Loupe.self, from: Data(legacy.utf8))
        let mark = Mark(tool: .loupe, points: [CGPoint(x: 200, y: 150)], color: .red, width: 4, loupe: lens)
        XCTAssertNil(mark.sourceArrow)
        XCTAssertEqual(lens.zoom, 2)
    }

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
