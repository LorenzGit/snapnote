import XCTest

final class EditorFlowTests: XCTestCase {
    #if targetEnvironment(simulator)
    func testImageLayers() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try the sample"]
        if !sample.exists { app.buttons["Open image"].tap() }
        sample.tap()
        let canvas = app.descendants(matching: .any)["canvas"].firstMatch
        if !canvas.waitForExistence(timeout: 4), sample.isHittable { sample.tap() }
        XCTAssertTrue(canvas.waitForExistence(timeout: 8))
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        func count(_ n: Int) {
            let matches = NSPredicate(format: "value == %@", "\(n) annotations")
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: matches, object: canvas)],
                                          timeout: 6), .completed)
        }
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        app.buttons["Copy image"].tap()
        app.buttons["Add image"].tap()
        capture("Import menu")
        app.buttons["Paste Image"].tap()
        count(1)
        capture("Imported image")
        point(0.725, 0.47).press(forDuration: 0.1, thenDragTo: point(0.8, 0.43))
        capture("Scaled image")
        app.buttons["Crop selected image"].tap()
        let crop = app.descendants(matching: .any)["cropSource"].firstMatch
        XCTAssertTrue(crop.waitForExistence(timeout: 5))
        crop.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).press(forDuration: 0.1,
            thenDragTo: crop.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)))
        capture("Trim image")
        app.buttons["Apply"].tap()
        point(0.55, 0.53).press(forDuration: 0.1, thenDragTo: point(0.4, 0.25))
        count(1)
        capture("Image outside")
        app.buttons["Add image"].tap()
        app.buttons["Paste Image"].tap()
        count(2)
        app.buttons["Image layers"].tap()
        XCTAssertTrue(app.buttons["Image 1"].waitForExistence(timeout: 5))
        capture("Layers list")
        app.buttons["Image 1"].tap()
        app.buttons["Crop selected image"].tap()
        app.buttons["Reset"].tap()
        app.buttons["Apply"].tap()
        app.buttons["Delete annotation"].tap()
        count(1)
        app.buttons["Undo"].tap()
        count(2)
        app.buttons["Save to Photos"].press(forDuration: 0.8)
        XCTAssertTrue(app.buttons["Save PNG to Files"].exists)
        app.buttons["Save Draft and Close"].tap()
        let draft = app.buttons.matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        draft.tap()
        count(2)
        app.buttons["Add image"].tap()
        app.buttons["Image Layers"].tap()
        app.buttons["Image 2"].tap()
        XCTAssertTrue(app.buttons["Crop selected image"].isHittable)
        capture("Reopened layers")
    }

    func testCustomArrowLabelAndTextDefaults() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try the sample"]
        if !sample.exists { app.buttons["Open image"].tap() }
        sample.tap()
        let canvas = app.descendants(matching: .any)["canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        app.buttons["Arrow"].tap()
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.47))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.55)))
        XCTAssertEqual(canvas.value as? String, "1 annotations")
        let style = app.buttons["Style"]
        style.tap()
        let background = app.switches["Black background"].firstMatch
        XCTAssertEqual(background.value as? String, "1")
        XCTAssertTrue(app.buttons["Add label"].isHittable)
        XCTAssertTrue(background.isHittable)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "Arrow style"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["Add label"].tap()
        let field = app.descendants(matching: .any)["annotationField"].firstMatch
        field.typeText("Move")
        app.buttons["Apply"].tap()
        app.buttons["Done"].tap()
        let labeled = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        labeled.name = "Labeled arrow"
        labeled.lifetime = .keepAlways
        add(labeled)
        style.tap()
        app.buttons["Edit label"].tap()
        XCTAssertEqual(field.value as? String, "Move")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
        app.buttons["Apply"].tap()
        XCTAssertTrue(app.buttons["Add label"].exists)
        app.buttons["Done"].tap()
        app.buttons["Text"].tap()
        style.tap()
        XCTAssertEqual(background.value as? String, "1")
    }

    func testLoupeSourceAndLabel() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try the sample"]
        if !sample.exists { app.buttons["Open image"].tap() }
        sample.tap()
        let canvas = app.descendants(matching: .any)["canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        app.buttons["Loupe"].tap()
        let source = point(0.30, 0.54)
        source.press(forDuration: 0.1, thenDragTo: point(0.69, 0.53))
        XCTAssertEqual(canvas.value as? String, "1 annotations")
        app.buttons["Style"].tap()
        let arrow = app.switches["Show source arrow"].firstMatch
        XCTAssertTrue(arrow.waitForExistence(timeout: 4))
        func toggle(_ control: XCUIElement) {
            // SwiftUI exposes the whole row as a switch. Tap the trailing control.
            control.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
                .withOffset(CGVector(dx: -28, dy: 0)).tap()
        }
        if arrow.value as? String != "1" { toggle(arrow) }
        XCTAssertEqual(arrow.value as? String, "1")
        capture("Loupe style")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Magnification'")).firstMatch.tap()
        for zoom in ["4×", "6×", "8×", "10×"] {
            XCTAssertTrue(app.buttons[zoom].exists, zoom)
        }
        capture("Loupe magnification")
        app.buttons["6×"].tap()
        app.buttons["Add label"].tap()
        app.descendants(matching: .any)["annotationField"].firstMatch.typeText("Detail")
        app.buttons["Apply"].tap()
        let background = app.switches["Black background"].firstMatch
        XCTAssertEqual(background.value as? String, "1")
        app.buttons["Done"].tap()
        capture("Labeled lens")
        source.press(forDuration: 0.1, thenDragTo: point(0.43, 0.48))
        XCTAssertEqual(canvas.value as? String, "1 annotations")
        capture("Moved source")
        app.buttons["Style"].tap()
        toggle(arrow)
        XCTAssertEqual(arrow.value as? String, "0")
        app.buttons["Done"].tap()
        capture("Hidden source arrow")
        app.buttons["Undo"].tap()
        XCTAssertEqual(canvas.value as? String, "1 annotations")
        point(0.69, 0.53).tap() // Undo clears selection.
        app.buttons["Style"].tap()
        XCTAssertEqual(arrow.value as? String, "1")
        toggle(background)
        XCTAssertEqual(background.value as? String, "0")
        app.buttons["Done"].tap()
        capture("Plain label")
    }

    func testCloseFromShareAction() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try the sample"]
        if !sample.exists { app.buttons["Open image"].tap() }
        sample.tap()
        app.buttons["Share PNG"].tap()
        let action = app.descendants(matching: .any)["Edit in SnapNote"].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 8))
        if !action.isHittable { app.swipeUp() }
        action.tap()
        let close = app.buttons["closeSharedEditor"]
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["canvas"].firstMatch.waitForExistence(timeout: 8))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        // Anchor to the extension's Close control. The host also has an Add image button.
        let wide = app.frame.width >= 440
        let offset = CGVector(dx: close.frame.width * (wide ? 7 : 3), dy: wide ? 0 : close.frame.height)
        close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(offset).tap()
        let menu = app.descendants(matching: .any)["Choose Photos"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let preview = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        preview.name = "Shared image menu"
        preview.lifetime = .keepAlways
        add(preview)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        screenshot.name = "Edit in SnapNote"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        close.tap()
        XCTAssertTrue(app.buttons["Share PNG"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Share PNG"].isHittable)
    }

    // Exercise the real Photos write only on a simulator, never in a personal library.
    func testSaveToPhotosKeepsEditableDraft() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try the sample"]
        if !sample.exists { app.buttons["Open image"].tap() }
        sample.tap()
        let canvas = app.descendants(matching: .any)["canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        app.buttons["Arrow"].tap()
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.55)))
        XCTAssertEqual(canvas.value as? String, "1 annotations")
        app.buttons["Save to Photos"].tap()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let permission = springboard.alerts.containing(.staticText, identifier: "SnapNote saves a copy of your annotated image to Photos.").firstMatch
        if permission.waitForExistence(timeout: 2) { permission.buttons["Allow"].tap() }
        let draft = app.buttons.matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        draft.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        XCTAssertEqual(canvas.value as? String, "1 annotations")
    }
    #endif

    func testCloseProtectsUnsavedChanges() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try the sample"]
        if !sample.exists { app.buttons["Open image"].tap() }
        sample.tap()
        let canvas = app.descendants(matching: .any)["canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        let close = app.buttons["Close"]
        close.tap()
        XCTAssertTrue(app.buttons["Open image"].waitForExistence(timeout: 5))
        if !sample.exists { app.buttons["Open image"].tap() }
        sample.tap()
        app.buttons["Arrow"].tap()
        func draw() {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.45)).press(forDuration: 0.1,
                thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.55)))
        }
        draw()
        close.tap()
        app.buttons["Keep Editing"].tap()
        XCTAssertEqual(canvas.value as? String, "1 annotations")
        close.tap()
        app.buttons["Save Draft and Close"].tap()
        let draft = app.buttons.matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        draft.tap()
        XCTAssertEqual(canvas.value as? String, "1 annotations")
        app.buttons["Arrow"].tap()
        draw()
        XCTAssertEqual(canvas.value as? String, "2 annotations")
        close.tap()
        app.buttons["Discard Changes"].tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        draft.tap()
        XCTAssertEqual(canvas.value as? String, "1 annotations")
    }

    func testToolbarRotatesAndRetractsAroundCanvas() throws {
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try the sample"]
        if !sample.exists { app.buttons["Open image"].tap() }
        sample.tap()
        let canvas = app.descendants(matching: .any)["canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        app.buttons["Box"].tap()
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.46)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.55)))

        let labels = ["Move", "Arrow", "Draw", "Box", "Ellipse", "Guide", "Text", "Loupe", "Style", "Crop or extend",
                      "Add footer note", "Edit text", "Delete annotation", "Undo", "Redo", "Copy image",
                      "Add image", "Share PNG", "Save to Photos", "Close", "Hide toolbar"]
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft, .landscapeRight] {
            XCUIDevice.shared.orientation = orientation
            // Orientation notifications arrive before UIKit finishes rotating the window.
            let settled = NSPredicate { _, _ in
                let screen = app.frame, image = canvas.frame, move = app.buttons["Move"].frame
                if orientation == .portrait {
                    return screen.height > screen.width && abs(move.minY - image.maxY) < 2
                }
                let onLeft = abs(image.maxX - screen.maxX) < 1 && move.midX < image.minX
                let onRight = abs(image.minX - screen.minX) < 1 && abs(move.minX - image.maxX) < 9
                let cutoutPhone = UIDevice.current.userInterfaceIdiom == .phone && screen.width > 2 * screen.height
                let expectLeft = cutoutPhone && orientation == .landscapeRight
                return screen.width > screen.height && (expectLeft ? onLeft : onRight)
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)],
                                          timeout: 6), .completed)
            let expanded = canvas.frame
            for label in labels {
                let button = app.buttons[label]
                XCTAssertTrue(button.isHittable, label)
                XCTAssertTrue(app.frame.contains(button.frame), label)
                if orientation != .portrait {
                    XCTAssertGreaterThanOrEqual(button.frame.minY, 17, label)
                    XCTAssertLessThanOrEqual(button.frame.maxY, app.frame.maxY - 17, label)
                }
                if orientation == .portrait { XCTAssertGreaterThanOrEqual(button.frame.minY, expanded.maxY - 1, label) }
                else if expanded.minX > app.frame.minX + 1 {
                    XCTAssertLessThanOrEqual(button.frame.maxX, expanded.minX + 1, label)
                } else {
                    XCTAssertGreaterThanOrEqual(button.frame.minX, expanded.maxX - 1, label)
                }
            }
            let screen = app.frame, move = app.buttons["Move"].frame
            let screenshot = XCUIScreen.main.screenshot()
            let dockSample = CGPoint(x: move.minX + 1, y: move.minY + 3)
            let edge: CGPoint
            let name: String
            if orientation == .portrait {
                edge = CGPoint(x: screen.midX * 0.5, y: screen.maxY - 1)
                name = "Portrait toolbar"
            } else {
                let leading = expanded.minX > screen.minX + 1
                edge = CGPoint(x: leading ? 1 : screen.maxX - 1, y: screen.midY)
                name = leading ? "Leading landscape toolbar" : "Trailing landscape toolbar"
            }
            XCTAssertEqual(pixel(in: screenshot.image, at: dockSample, screen: screen.size),
                           pixel(in: screenshot.image, at: edge, screen: screen.size),
                           "The toolbar background should reach the physical display edge")
            let attachment = XCTAttachment(screenshot: screenshot)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
            app.buttons["Hide toolbar"].tap()
            XCTAssertTrue(app.buttons["Show toolbar"].isHittable)
            XCTAssertFalse(app.buttons["Box"].exists)
            if orientation == .portrait { XCTAssertGreaterThan(canvas.frame.height, expanded.height + 40) }
            else { XCTAssertGreaterThan(canvas.frame.width, expanded.width + 40) }
            app.buttons["Show toolbar"].tap()
            XCTAssertTrue(app.buttons["Box"].isSelected)
            XCTAssertEqual(canvas.value as? String, "1 annotations")
        }
    }

    func testZoomRendersInDisplayCutoutMargins() throws {
        let app = XCUIApplication()
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft, .landscapeRight] {
            XCUIDevice.shared.orientation = orientation
            app.launch()
            let sample = app.buttons["Try the sample"]
            if !sample.exists { app.buttons["Open image"].tap() }
            sample.tap()
            let canvas = app.descendants(matching: .any)["canvas"].firstMatch
            XCTAssertTrue(canvas.waitForExistence(timeout: 5))
            let size = app.frame.size
            var probes = [CGPoint(x: size.width * 0.28, y: 12)]
            if orientation != .portrait {
                let leadingDock = canvas.frame.minX > app.frame.minX + 1
                probes = [CGPoint(x: leadingDock ? size.width - 36 : 36, y: size.height * 0.30)]
            }
            let fitted = XCUIScreen.main.screenshot().image
            if orientation != .portrait && UIDevice.current.userInterfaceIdiom == .phone && size.width > size.height * 2 {
                // This point is beside the Island, inside its safe-area margin. At fit it must show the canvas.
                let color = pixel(in: fitted, at: probes[0], screen: size)
                let channel = Int(color[0])
                XCTAssertTrue((12...18).contains(channel) || (234...240).contains(channel), "Fitted image overlaps the Island margin: " + String(describing: color))
                XCTAssertEqual(color[0], color[1])
                XCTAssertEqual(color[1], color[2])
            }
            canvas.pinch(withScale: 3.5, velocity: 4)
            canvas.pinch(withScale: 3.5, velocity: 4)
            let zoomed = XCUIScreen.main.screenshot()
            for point in probes {
                XCTAssertNotEqual(pixel(in: fitted, at: point, screen: size),
                                  pixel(in: zoomed.image, at: point, screen: size),
                                  "Zoomed image should paint the display margin at \(point)")
            }
            let capture = XCTAttachment(screenshot: zoomed)
            capture.name = "Zoomed display edge \(orientation.rawValue)"
            capture.lifetime = .keepAlways
            add(capture)
            XCTAssertTrue(app.buttons["Save to Photos"].isHittable)
            XCTAssertEqual(canvas.value as? String, "0 annotations")
            app.terminate()
        }
    }

    private func pixel(in image: UIImage, at point: CGPoint, screen: CGSize) -> [UInt8] {
        var rgba = [UInt8](repeating: 0, count: 4)
        rgba.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                    bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            UIGraphicsPushContext(context)
            image.draw(in: CGRect(origin: CGPoint(x: -point.x, y: -point.y), size: screen))
            UIGraphicsPopContext()
        }
        return rgba
    }

    func testDrawInBlankSpaceAndUndoWhiteExtension() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try the sample"]
        if !sample.exists { app.buttons["Open image"].tap() }
        sample.tap()
        let canvas = app.descendants(matching: .any)["canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        app.buttons["Box"].tap()
        let before = XCUIScreen.main.screenshot().image
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.18))
        start.press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3)))
        XCTAssertEqual(canvas.value as? String, "1 annotations")
        let after = XCUIScreen.main.screenshot()
        let capture = XCTAttachment(screenshot: after)
        capture.name = "Box above the photo"
        capture.lifetime = .keepAlways
        add(capture)
        let screen = app.frame.size
        let probe = try XCTUnwrap(stride(from: canvas.frame.minY + 50, to: canvas.frame.midY, by: 3).first { y in
            let point = CGPoint(x: canvas.frame.midX, y: y)
            let white = pixel(in: after.image, at: point, screen: screen).prefix(3).allSatisfy { $0 == 255 }
            return white && pixel(in: before, at: point, screen: screen).first != 255
        })
        app.buttons["Undo"].tap()
        XCTAssertEqual(canvas.value as? String, "0 annotations")
        let point = CGPoint(x: canvas.frame.midX, y: probe)
        XCTAssertEqual(pixel(in: before, at: point, screen: screen),
                       pixel(in: XCUIScreen.main.screenshot().image, at: point, screen: screen))
    }

    func testDrawEditCropUndoAndReopen() throws {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launch()
        let sample = app.buttons["Try the sample"]
        if !sample.exists { app.buttons["Open image"].tap() }
        sample.tap()

        let canvas = app.descendants(matching: .any)["canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        func drag() { point(0.23, 0.47).press(forDuration: 0.05, thenDragTo: point(0.62, 0.55)) }

        for (index, tool) in ["Arrow", "Draw", "Box", "Ellipse", "Guide"].enumerated() {
            app.buttons[tool].tap()
            drag()
            XCTAssertEqual(canvas.value as? String, "\(index + 1) annotations")
        }
        app.buttons["Text"].tap()
        point(0.32, 0.46).tap()
        let field = app.textViews.firstMatch
        if field.exists { field.typeText("Review this") }
        else { app.textFields.firstMatch.typeText("Review this") }
        app.buttons["Apply"].tap()
        XCTAssertEqual(canvas.value as? String, "6 annotations")
        app.buttons["Crop or extend"].tap()
        // In crop mode the image is inset by 32 points on each side.
        let left = canvas.coordinate(withNormalizedOffset: CGVector(dx: 32/canvas.frame.width, dy: 0.5))
        left.press(forDuration: 0.05, thenDragTo: point(0.22, 0.5))
        app.buttons["Apply crop"].tap()
        XCTAssertEqual(canvas.value as? String, "0 annotations")
        app.buttons["Undo"].tap()
        XCTAssertEqual(canvas.value as? String, "6 annotations")
        app.buttons["Redo"].tap()
        XCTAssertEqual(canvas.value as? String, "0 annotations")
        app.buttons["Undo"].tap()
        app.buttons["Save to Photos"].press(forDuration: 0.8)
        app.buttons["Save Draft and Close"].tap()
        let draft = app.buttons.matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        draft.tap()
        XCTAssertEqual(canvas.value as? String, "6 annotations")
        app.buttons["Move"].tap()
        point(0.62, 0.55).tap()
        app.buttons["Delete annotation"].tap()
        XCTAssertEqual(canvas.value as? String, "5 annotations")
        app.buttons["Add footer note"].tap()
        app.descendants(matching: .any)["annotationField"].firstMatch.typeText("Align the middle card.")
        app.buttons["Apply"].tap()
        XCTAssertEqual(app.buttons["Edit footer note"].value as? String, "Align the middle card.")
        app.buttons["Hide toolbar"].tap()
        let screen = app.frame
        let screenshot = XCUIScreen.main.screenshot()
        let capture = XCTAttachment(screenshot: screenshot)
        capture.name = "Image with white footer"
        capture.lifetime = .keepAlways
        add(capture)
        // The sample has a cream background at its outer edges. Only the note is pure white there.
        let whiteRow = try XCTUnwrap(stride(from: screen.midY, to: screen.maxY - 60, by: 4).first { y in
            let color = pixel(in: screenshot.image, at: CGPoint(x: screen.maxX * 0.95, y: y), screen: screen.size)
            return color.prefix(3).allSatisfy { $0 == 255 }
        })
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: screen.midX, dy: whiteRow + 3)).tap()
        XCTAssertEqual(app.descendants(matching: .any)["annotationField"].firstMatch.value as? String, "Align the middle card.")
        app.buttons["Cancel"].tap()
        app.buttons["Show toolbar"].tap()
        app.buttons["Copy image"].tap()
        app.buttons["Save to Photos"].press(forDuration: 0.8)
        app.buttons["Save Draft and Close"].tap()
        app.buttons["Open image"].tap()
        app.buttons["Paste image"].tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        XCTAssertEqual(canvas.value as? String, "0 annotations")
    }
}
