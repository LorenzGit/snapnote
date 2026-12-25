import SwiftUI

enum LoupeShape: String, Codable, CaseIterable {
    case circle = "Circle", rectangle = "Rectangle"
}

struct Loupe: Codable, Equatable {
    var source: CGPoint
    var diameter: CGFloat
    var shape: LoupeShape
    var zoom: CGFloat
    // Older drafts lack this key and should keep their original appearance.
    var showsArrow: Bool? = true

    static let zoomLevels: [CGFloat] = [4, 6, 8, 10]
    static let defaultZoom: CGFloat = 6

    static func preferredZoom(_ saved: CGFloat) -> CGFloat {
        zoomLevels.contains(saved) ? saved : defaultZoom
    }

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
        if Loupe.zoomLevels.contains(document.activeLoupeZoom) {
            Picker("Magnification", selection: Binding(get: { document.activeLoupeZoom }, set: {
                document.setLoupeStyle(shape: document.activeLoupeShape, zoom: $0)
            })) {
                ForEach(Loupe.zoomLevels, id: \.self) { Text(Loupe.zoomLabel($0)).tag($0) }
            }
        } else {
            // Preserve a legacy draft's zoom until the user chooses a new one.
            Menu {
                ForEach(Loupe.zoomLevels, id: \.self) { zoom in
                    Button(Loupe.zoomLabel(zoom)) {
                        document.setLoupeStyle(shape: document.activeLoupeShape, zoom: zoom)
                    }
                }
            } label: {
                LabeledContent("Magnification", value: Loupe.zoomLabel(document.activeLoupeZoom))
            }
        }
        Toggle("Show source arrow", isOn: Binding(get: { document.activeLoupeArrow }, set: document.setLoupeArrow))
    }
}

struct LoupeGeometry {
    let frame: CGRect
    let arrow: ArrowGeometry?
    let labelFont: DrawingFont
    let labelBounds: CGRect
    let labelRect: CGRect
    let labelScale: CGFloat
    let bounds: CGRect

    init?(_ mark: Mark, imageSize: CGSize?) {
        guard let lens = mark.loupe, let center = mark.points.first else { return nil }
        frame = lens.frame(at: center)
        arrow = mark.sourceArrow
        labelFont = .systemFont(ofSize: mark.fontSize, weight: .semibold)
        if mark.text.isEmpty {
            labelBounds = .null
            labelRect = .null
            labelScale = 1
        } else {
            let metrics = LabelMetrics(mark, font: labelFont, imageSize: imageSize)
            labelScale = metrics.scale
            let box = metrics.box
            // Keep the caption above the lens unless the source or connector crosses it.
            let gap = mark.width / 2 + 14
            let above = CGRect(x: center.x - box.width / 2, y: frame.minY - gap - box.height,
                               width: box.width, height: box.height)
            let clearance = above.insetBy(dx: -max(mark.width * 2, 6), dy: -6)
            let rise = center.y - lens.source.y
            let crosses = rise > 0 && lens.source.y <= clearance.maxY
                && abs(lens.source.x - center.x) * (center.y - clearance.maxY) <= clearance.width / 2 * rise
            labelBounds = crosses || clearance.intersects(lens.sourceFrame)
                ? CGRect(x: above.minX, y: frame.maxY + gap, width: box.width, height: box.height)
                : above
            labelRect = labelBounds.insetBy(dx: metrics.padding.width * labelScale / 2,
                                           dy: metrics.padding.height * labelScale / 2)
        }
        bounds = frame.insetBy(dx: -mark.width/2, dy: -mark.width/2)
            .union(arrow?.bounds ?? .null).union(labelBounds)
    }
}

extension Mark {
    var sourceArrow: ArrowGeometry? {
        guard let loupe, loupe.showsArrow == true, let center = points.first else { return nil }
        let dx = loupe.source.x - center.x, dy = loupe.source.y - center.y
        // Intersect the ray with the actual rim so the head fits the exposed length.
        let radius = loupe.diameter / 2
        guard radius > 0 else { return nil }
        let distance = loupe.shape == .circle ? hypot(dx, dy) / radius : max(abs(dx) * 2 / bounds.width, abs(dy) / radius)
        guard distance > 1 else { return nil }
        let fraction = 1 / distance
        let rim = CGPoint(x: center.x + dx * fraction, y: center.y + dy * fraction)
        return ArrowGeometry(Mark(tool: .arrow, points: [rim, loupe.source], color: color, width: width))
    }

    func hitsLoupe(_ point: CGPoint, imageSize: CGSize, tolerance: CGFloat) -> Bool {
        guard let layout = LoupeGeometry(self, imageSize: imageSize) else { return false }
        if containsLens(point) || layout.labelBounds.contains(point) { return true }
        guard let arrow = layout.arrow else { return false }
        return hypot(point.x-arrow.end.x, point.y-arrow.end.y) <= tolerance
            || arrow.contains(point, minimumTolerance: tolerance * 0.6)
    }

    func containsLens(_ point: CGPoint) -> Bool {
        guard let loupe else { return false }
        return loupe.path(in: bounds).contains(point)
    }

    enum LensHandle { case source, resize }

    private var resizePoint: CGPoint {
        let fraction: CGFloat = loupe?.shape == .circle ? sqrt(0.5) : 1
        return CGPoint(x: bounds.midX + bounds.width * fraction / 2, y: bounds.midY + bounds.height * fraction / 2)
    }

    func lensHandle(at point: CGPoint, tolerance: CGFloat, selected: Bool = true) -> LensHandle? {
        guard let loupe else { return nil }
        let resizeDistance = hypot(point.x-resizePoint.x, point.y-resizePoint.y)
        let tipDistance = hypot(point.x-loupe.source.x, point.y-loupe.source.y)
        if tipDistance <= tolerance, (!selected || tipDistance < resizeDistance),
           !containsLens(point), sourceArrow != nil { return .source }
        guard selected else { return nil }
        if resizeDistance <= min(tolerance, loupe.diameter * 0.35) { return .resize }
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
