import AppKit
import Carbon
import XCTest
@testable import SnapNote

final class LaunchTests: XCTestCase {
    override class func setUp() { super.setUp(); _ = NSApplication.shared }

    private final class EditorWindow: NSWindow {
        var raised = false
        override func orderFrontRegardless() {
            raised = true
            super.orderFrontRegardless()
        }
    }

    func testSuccessfulCaptureRaisesHiddenEditorWithoutPinningIt() {
        let delegate = AppDelegate()
        let window = EditorWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 440),
                                  styleMask: [.titled, .miniaturizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        delegate.window = window
        defer { window.close() }
        window.orderOut(nil)
        NSApp.hide(nil)
        let image = NSImage(size: NSSize(width: 200, height: 100))
        delegate.presentCapture(image)
        XCTAssertTrue(delegate.document.image === image)
        XCTAssertFalse(NSApp.isHidden)
        XCTAssertTrue(window.isVisible)
        XCTAssertTrue(window.raised)
        XCTAssertTrue(window.collectionBehavior.contains(.moveToActiveSpace))
        XCTAssertEqual(window.level, .normal)
    }

    func testCaptureFailureDistinguishesUpdateFromDenialAndCancellation() throws {
        let failure = try XCTUnwrap(AppDelegate.captureFailure("could not create image from rect"))
        XCTAssertTrue(failure.contains("⌘Q"))
        XCTAssertFalse(failure.contains("System Settings"))
        let denied = try XCTUnwrap(AppDelegate.captureFailure("Permission denied"))
        XCTAssertTrue(denied.contains("Screen & System Audio Recording"))
        XCTAssertNil(AppDelegate.captureFailure(""))
        XCTAssertNil(AppDelegate.captureFailure("User cancelled"))
    }

    private func launchEvent(reason: AEKeyword? = nil, id: AEEventID = kAEOpenApplication) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: id, targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let reason { event.setParam(NSAppleEventDescriptor(enumCode: reason), forKeyword: keyAEPropData) }
        return event
    }

    func testAutomaticLaunchStaysHiddenButReopenShowsEditor() {
        for reason in [keyAELaunchedAsLogInItem, keyAELaunchedAsServiceItem] {
            let delegate = AppDelegate()
            delegate.window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 680, height: 440), styleMask: [.titled], backing: .buffered, defer: false)
            delegate.window.isReleasedWhenClosed = false
            defer { delegate.window.close() }
            delegate.presentAtLaunch(event: launchEvent(reason: reason))
            XCTAssertFalse(delegate.window.isVisible)
            XCTAssertTrue(delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false))
            XCTAssertTrue(delegate.window.isVisible)
        }
    }

    func testManualLaunchShowsEditor() {
        for event in [nil, launchEvent(), launchEvent(reason: keyAELaunchedAsLogInItem, id: kAEReopenApplication)] {
            let delegate = AppDelegate()
            delegate.window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 680, height: 440), styleMask: [.titled], backing: .buffered, defer: false)
            delegate.window.isReleasedWhenClosed = false
            defer { delegate.window.close() }
            delegate.presentAtLaunch(event: event)
            XCTAssertTrue(delegate.window.isVisible)
        }
    }
}
