import SwiftUI

enum LoupeShape: String, Codable, CaseIterable {
    case circle = "Circle", rectangle = "Rectangle"
}

struct Loupe: Codable, Equatable {
    var source: CGPoint
    var diameter: CGFloat
    var shape: LoupeShape
    var zoom: CGFloat

    static let zoomLevels: [CGFloat] = [1.5, 2, 3, 4, 6]
    static func zoomLabel(_ value: CGFloat) -> String { "\(value.formatted())×" }

    func frame(at center: CGPoint) -> CGRect {
        let width = shape == .circle ? diameter : diameter * 1.4
        return CGRect(x: center.x-width/2, y: center.y-diameter/2, width: width, height: diameter)
    }

    var sourceFrame: CGRect {
        let size = frame(at: source).size
        return CGRect(x: source.x-size.width/(2*zoom), y: source.y-size.height/(2*zoom),
                      width: size.width/zoom, height: size.height/zoom)
    }

    func path(in rect: CGRect) -> CGPath {
        shape == .circle ? CGPath(ellipseIn: rect, transform: nil) : CGPath(rect: rect, transform: nil)
    }

}

struct LoupeSettings: View {
    @ObservedObject var document: Document

    var body: some View {
        Picker("Lens shape", selection: Binding(get: { document.activeLoupeShape }, set: {
            document.setLoupeStyle(shape: $0, zoom: document.activeLoupeZoom)
        })) {
            ForEach(LoupeShape.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        Picker("Magnification", selection: Binding(get: { document.activeLoupeZoom }, set: {
            document.setLoupeStyle(shape: document.activeLoupeShape, zoom: $0)
        })) {
            ForEach(Loupe.zoomLevels, id: \.self) { Text(Loupe.zoomLabel($0)).tag($0) }
        }
    }
}

extension Mark {
    func containsLens(_ point: CGPoint) -> Bool {
        guard let loupe else { return false }
        return loupe.path(in: bounds).contains(point)
    }

    enum LensHandle { case source, resize }

    private var resizePoint: CGPoint {
        let fraction: CGFloat = loupe?.shape == .circle ? sqrt(0.5) : 1
        return CGPoint(x: bounds.midX + bounds.width * fraction / 2, y: bounds.midY + bounds.height * fraction / 2)
    }

    func lensHandle(at point: CGPoint, tolerance: CGFloat) -> LensHandle? {
        guard let loupe else { return nil }
        if hypot(point.x-resizePoint.x, point.y-resizePoint.y) <= tolerance { return .resize }
        if !bounds.intersects(loupe.sourceFrame), loupe.path(in: loupe.sourceFrame).contains(point) { return .source }
        return nil
    }

    func draggingLensHandle(_ handle: LensHandle, from start: CGPoint, to end: CGPoint, imageSize: CGSize) -> Mark {
        guard var lens = loupe, let center = points.first else { return self }
        let dx = end.x-start.x, dy = end.y-start.y
        switch handle {
        case .source:
            lens.source = CGPoint(x: min(imageSize.width, max(0, lens.source.x+dx)),
                                  y: min(imageSize.height, max(0, lens.source.y+dy)))
        case .resize:
            let x = resizePoint.x-center.x, y = resizePoint.y-center.y
            let ratio = 1 + (dx*x + dy*y) / max(0.0001, x*x+y*y)
            let shortSide = min(imageSize.width, imageSize.height)
            lens.diameter = min(max(shortSide*0.07, lens.diameter*ratio), max(imageSize.width, imageSize.height)*1.5)
        }
        var copy = self
        copy.loupe = lens
        return copy
    }

    func drawLoupeControls(in context: CGContext, scale: CGFloat) {
        guard let loupe else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineDash(phase: 0, lengths: [])
        context.setLineWidth(1.5/scale)
        let handle = CGRect(x: resizePoint.x-5/scale, y: resizePoint.y-5/scale, width: 10/scale, height: 10/scale)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fillEllipse(in: handle)
        context.setStrokeColor(InkColor.systemBlue.cgColor)
        context.strokeEllipse(in: handle)
        guard !bounds.intersects(loupe.sourceFrame) else { return }
        let path = loupe.path(in: loupe.sourceFrame)
        context.setLineWidth(2.5/scale)
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.9))
        context.addPath(path)
        context.strokePath()
        context.setLineWidth(1.2/scale)
        context.setLineDash(phase: 0, lengths: [4/scale, 3/scale])
        context.setStrokeColor(CGColor(gray: 0.1, alpha: 1))
        context.addPath(path)
        context.strokePath()
    }
}
