import AppKit
import XCTest
@testable import SnapNote

extension AnnotationCanvas {
    func windowPoint(forImagePoint point: CGPoint) -> CGPoint {
        convert(CGPoint(x: imageRect.minX + point.x * zoom,
                        y: imageRect.minY + point.y * zoom), to: nil)
    }
}

final class OutsideCanvasTests: XCTestCase {
    func testExportIncludesEveryDrawingToolOutsideThePhoto() throws {
        _ = NSApplication.shared
        let size = CGSize(width: 120, height: 80)
        let image = NSImage(size: size, flipped: true) { rect in
            NSColor.blue.setFill()
            rect.fill()
            return true
        }
        for tool in [Tool.pen, .arrow, .rectangle, .ellipse, .text, .guide] {
            let a = CGPoint(x: -45, y: -42), b = CGPoint(x: -12, y: -9)
            let mark = Mark(tool: tool, points: [a, b], color: .red, width: 4, text: "A")
            let doc = Document()
            doc.load(image)
            doc.commit([mark])
            let page = doc.paperBounds
            XCTAssertLessThan(page.minX, 0, tool.rawValue)
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: Renderer.export(image: image, marks: [mark], blurb: "", scale: 1)))
            XCTAssertEqual(bitmap.pixelsWide, Int(page.width))
            XCTAssertEqual(bitmap.pixelsHigh, Int(page.height))
            var red = 0, white = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<Int(-page.minX) {
                    let color = try XCTUnwrap(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                    if color.redComponent > 0.8 && color.greenComponent < 0.2 { red += 1 }
                    if color.redComponent > 0.99 && color.greenComponent > 0.99 && color.blueComponent > 0.99 { white += 1 }
                }
            }
            XCTAssertGreaterThan(red, 8, tool.rawValue)
            XCTAssertGreaterThan(white, 8, tool.rawValue)
            doc.undo()
            XCTAssertEqual(doc.paperBounds, CGRect(origin: .zero, size: size))
            doc.redo()
            XCTAssertEqual(doc.paperBounds, page)
        }
    }
}
