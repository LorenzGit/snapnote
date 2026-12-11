#if os(iOS)
import UIKit

typealias InkColor = UIColor
typealias DrawingFont = UIFont
typealias DrawingImage = UIImage
typealias DrawingPath = UIBezierPath

extension UIBezierPath {
    func line(to point: CGPoint) { addLine(to: point) }
    func curve(to point: CGPoint, controlPoint1: CGPoint, controlPoint2: CGPoint) {
        addCurve(to: point, controlPoint1: controlPoint1, controlPoint2: controlPoint2)
    }
}
#else
import AppKit

typealias InkColor = NSColor
typealias DrawingFont = NSFont
typealias DrawingImage = NSImage
typealias DrawingPath = NSBezierPath
#endif
