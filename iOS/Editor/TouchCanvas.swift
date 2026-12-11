import SwiftUI

struct TouchCanvas: UIViewRepresentable {
    @ObservedObject var document: Document
    let displayImage: (UIImage) -> UIImage
    var constrainShape: Bool
    let viewport: CGRect
    let fittedViewport: CGRect
    let updateIslandSide: (Bool) -> Void
    let editNote: () -> Void
    let editText: (Mark) -> Void

    func makeUIView(context: Context) -> ImageSurface {
        ImageSurface(document: document, displayImage: displayImage, updateIslandSide: updateIslandSide, editNote: editNote, editText: editText)
    }

    func updateUIView(_ view: ImageSurface, context: Context) {
        view.constrainShape = constrainShape
        view.updateViewport(viewport, fit: fittedViewport)
        view.setNeedsDisplay()
    }
}

// Claim a one-finger stroke immediately so a presenting share sheet cannot turn it into a dismiss drag.
private final class StrokeRecognizer: UIGestureRecognizer {
    private var surface: ImageSurface? { view as? ImageSurface }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard numberOfTouches == 1 else {
            surface?.cancelDrag()
            state = .cancelled
            return
        }
        surface?.beginStroke(touches, event: event)
        state = .began
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        surface?.continueStroke(touches, event: event)
        state = .changed
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        surface?.finishStroke(touches)
        state = .ended
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        surface?.cancelDrag()
        state = .cancelled
    }
}

final class ImageSurface: UIView, UIGestureRecognizerDelegate {
    let document: Document
    let editNote: () -> Void
    let editText: (Mark) -> Void
    var constrainShape = false
    let displayImage: (UIImage) -> UIImage
    private let updateIslandSide: (Bool) -> Void
    private var lastIslandSide: Bool?
    private var sceneObservation: NSKeyValueObservation?
    private var draft: Mark?
    private var original: Mark?
    private var start: CGPoint?
    private var handle: Int?
    private var initialCrop: CGRect?
    // Fit the whole image in the unobstructed editor, but draw zoomed pixels across the full surface.
    private var viewport = CGRect.zero
    private var fittedViewport = CGRect.zero
    private var footer: ImageFooter?
    private var displayedNote = ""
    private var magnification: CGFloat = 1
    private var offset = CGPoint.zero
    private var cropping = false
    private weak var displayedImage: UIImage?
    private weak var drawingTouch: UITouch?

    init(document: Document, displayImage: @escaping (UIImage) -> UIImage, updateIslandSide: @escaping (Bool) -> Void, editNote: @escaping () -> Void, editText: @escaping (Mark) -> Void) {
        self.displayImage = displayImage
        self.updateIslandSide = updateIslandSide
        self.document = document
        self.editNote = editNote
        self.editText = editText
        super.init(frame: .zero)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        isAccessibilityElement = true
        accessibilityLabel = "Image canvas"
        accessibilityHint = "Pinch to zoom. Pan with two fingers."
        accessibilityIdentifier = "canvas"
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(zoomed(_:)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.minimumNumberOfTouches = 2
        for gesture in [StrokeRecognizer(target: nil, action: nil), pinch, pan] {
            gesture.delegate = self
            addGestureRecognizer(gesture)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // A 180-degree turn changes the scene orientation without resizing the canvas.
        sceneObservation = window?.windowScene?.observe(\.effectiveGeometry, options: [.initial, .new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.updateOrientation() }
        }
    }

    private func updateOrientation() {
        guard let scene = window?.windowScene else { return }
        let orientation: UIInterfaceOrientation
        if #available(iOS 26, *) { orientation = scene.effectiveGeometry.interfaceOrientation }
        else { orientation = scene.interfaceOrientation }
        let islandOnRight = traitCollection.userInterfaceIdiom == .phone && orientation == .landscapeLeft
        if lastIslandSide != islandOnRight {
            lastIslandSide = islandOnRight
            updateIslandSide(islandOnRight)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { otherGestureRecognizer.view === self }

    private var size: CGSize { document.image?.size ?? CGSize(width: 1, height: 1) }
    private var contentHeight: CGFloat { footer?.bounds.maxY ?? size.height }
    private var scale: CGFloat {
        let margin: CGFloat = cropping ? 64 : 0
        return max(0.001, min((fittedViewport.width-margin)/size.width, (fittedViewport.height-margin)/contentHeight) * magnification)
    }
    private var origin: CGPoint {
        CGPoint(x: fittedViewport.midX + offset.x - size.width*scale/2, y: fittedViewport.midY + offset.y - contentHeight*scale/2)
    }
    private func imagePoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x-origin.x)/scale, y: (p.y-origin.y)/scale)
    }
    override var accessibilityFrame: CGRect {
        get { UIAccessibility.convertToScreenCoordinates(cropping ? fittedViewport : viewport, in: self) }
        set { super.accessibilityFrame = newValue }
    }
    func updateViewport(_ rect: CGRect, fit: CGRect) {
        let imageChanged = displayedImage !== document.image
        let cropChanged = cropping != (document.cropRect != nil)
        let note = document.cropRect == nil ? document.blurb : ""
        if imageChanged || displayedNote != note {
            displayedNote = note
            footer = ImageFooter(note: note, imageSize: size)
        }
        fittedViewport = fit.isEmpty ? rect : fit
        viewport = rect
        if imageChanged || cropChanged {
            displayedImage = document.image
            cropping = document.cropRect != nil
            magnification = 1
            offset = .zero
            clearDrag()
        }
        clampOffset()
        accessibilityValue = "\(document.marks.count) annotations"
    }
    private func clampOffset() {
        let x = max(0, (size.width*scale-fittedViewport.width)/2)
        let y = max(0, (contentHeight*scale-fittedViewport.height)/2)
        offset = CGPoint(x: min(x,max(-x,offset.x)), y: min(y,max(-y,offset.y)))
    }
    @objc private func zoomed(_ gesture: UIPinchGestureRecognizer) {
        guard !cropping else { return }
        let center = gesture.location(in: self)
        let focus = imagePoint(center)
        magnification = min(8, max(1, magnification * gesture.scale))
        gesture.scale = 1
        offset = CGPoint(x: center.x-fittedViewport.midX-(focus.x-size.width/2)*scale,
                         y: center.y-fittedViewport.midY-(focus.y-contentHeight/2)*scale)
        clampOffset()
        setNeedsDisplay()
    }
    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        guard !cropping else { return }
        let delta = gesture.translation(in: self)
        offset.x += delta.x
        offset.y += delta.y
        gesture.setTranslation(.zero, in: self)
        clampOffset()
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let image = document.image, let cg = UIGraphicsGetCurrentContext() else { return }
        if magnification == 1 { cg.clip(to: fittedViewport) }
        cg.translateBy(x: origin.x, y: origin.y)
        cg.scaleBy(x: scale, y: scale)
        if let crop = document.cropRect {
            UIColor.black.setFill()
            cg.fill(crop)
        }
        let imageBounds = CGRect(origin: .zero, size: size)
        cg.saveGState()
        cg.clip(to: imageBounds)
        UIColor.white.setFill()
        cg.fill(imageBounds)
        displayImage(image).draw(in: imageBounds)
        for mark in document.marks where mark.id != draft?.id { Renderer.draw(mark, imageSize: size) }
        if let draft { Renderer.draw(draft, imageSize: size) }
        cg.restoreGState()

        footer?.draw(in: cg)

        if let crop = document.cropRect {
            let shade = UIBezierPath(rect: imageBounds.union(crop))
            shade.append(UIBezierPath(rect: crop))
            shade.usesEvenOddFillRule = true
            UIColor.black.withAlphaComponent(0.55).setFill()
            shade.fill()
            cg.setStrokeColor(UIColor.white.cgColor)
            cg.stroke(crop, width: 1.5/scale)
            cropHandles(crop).forEach { drawHandle($0, in: cg, color: .black) }
        } else if let selected = document.selectedMark {
            let mark = draft ?? selected
            let arrow = ArrowGeometry(mark, imageSize: size)
            let box = (arrow?.bounds ?? mark.bounds).insetBy(dx: -3/scale, dy: -3/scale)
            cg.saveGState()
            cg.setStrokeColor(UIColor.systemBlue.cgColor)
            cg.setLineDash(phase: 0, lengths: [4/scale, 3/scale])
            cg.stroke(box, width: 1/scale)
            cg.restoreGState()
            if let arrow { [arrow.start, arrow.handle, arrow.end].forEach { drawHandle($0, in: cg, color: .systemBlue) } }
        }
    }
    private func drawHandle(_ point: CGPoint, in cg: CGContext, color: UIColor) {
        let r = 5/scale
        let box = CGRect(x: point.x-r, y: point.y-r, width: r*2, height: r*2)
        cg.setFillColor(UIColor.white.cgColor)
        cg.fillEllipse(in: box)
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(1.5/scale)
        cg.strokeEllipse(in: box)
    }
    private func cropHandles(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x:r.minX,y:r.minY), CGPoint(x:r.midX,y:r.minY), CGPoint(x:r.maxX,y:r.minY),
         CGPoint(x:r.maxX,y:r.midY), CGPoint(x:r.maxX,y:r.maxY), CGPoint(x:r.midX,y:r.maxY),
         CGPoint(x:r.minX,y:r.maxY), CGPoint(x:r.minX,y:r.midY)]
    }
    private func nearest(_ points: [CGPoint], to p: CGPoint) -> Int? {
        let distances = points.map { hypot($0.x-p.x, $0.y-p.y) }
        guard let min = distances.min(), min <= 21/scale else { return nil }
        return distances.firstIndex(of: min)
    }
    private func clearDrag() {
        draft = nil
        original = nil
        start = nil
        initialCrop = nil
        handle = nil
        drawingTouch = nil
    }
    fileprivate func cancelDrag() {
        if let initialCrop { document.cropRect = initialCrop }
        clearDrag()
        setNeedsDisplay()
    }

    fileprivate func beginStroke(_ touches: Set<UITouch>, event: UIEvent) {
        guard let touch = touches.first else { return }
        drawingTouch = touch
        let p = imagePoint(touch.location(in: self))
        start = p
        if footer?.bounds.contains(p) == true { return }
        if let crop = document.cropRect {
            handle = nearest(cropHandles(crop), to: p)
            if handle == nil {
                let tolerance = 14/scale
                if (crop.minX...crop.maxX).contains(p.x) {
                    if abs(p.y-crop.minY) < tolerance { handle = 1 }
                    else if abs(p.y-crop.maxY) < tolerance { handle = 5 }
                }
                if (crop.minY...crop.maxY).contains(p.y) {
                    if abs(p.x-crop.minX) < tolerance { handle = 7 }
                    else if abs(p.x-crop.maxX) < tolerance { handle = 3 }
                }
            }
            if handle != nil || crop.contains(p) { initialCrop = crop }
            return
        }
        if let selected = document.selectedArrow, let arrow = ArrowGeometry(selected, imageSize: size),
           let index = nearest([arrow.start, arrow.handle, arrow.end], to: p) {
            handle = index
            original = selected
            draft = selected
            return
        }
        guard CGRect(origin: .zero, size: size).contains(p) else { clearDrag(); return }
        if document.tool == .select {
            let hit = document.marks.last { mark in
                if let guide = GuideGeometry(mark, imageSize: size) { return guide.contains(p, tolerance: 14/scale) }
                if let arrow = ArrowGeometry(mark, imageSize: size) { return arrow.contains(p, minimumTolerance: 14/scale) }
                return mark.bounds.insetBy(dx: -6/scale, dy: -6/scale).contains(p)
            }
            document.selected = hit?.id
            original = hit
            draft = hit
        } else {
            document.selected = nil
            let tool = document.tool
            var mark = Mark(tool: tool, points: [p], color: document.color, width: document.width)
            if tool == .text {
                mark.fontSize = document.fontSize
                mark.textBackground = document.textBackground
            } else if tool == .arrow {
                mark.text = document.arrowLabel
                mark.fontSize = document.arrowFontSize
                mark.textBackground = document.arrowTextBackground
                mark.bend = document.arrowBend
            } else if tool == .guide {
                mark.guideAxis = document.guideAxis
                mark.showsPercentage = document.guidePercentage
                mark = GuideGeometry.positioned(mark, at: p, imageSize: size)
            }
            draft = mark
        }
        setNeedsDisplay()
    }

    private func move(to location: CGPoint) {
        guard let start else { return }
        var p = imagePoint(location)
        if let initialCrop {
            let dx = p.x-start.x, dy = p.y-start.y
            guard let handle else { document.cropRect = initialCrop.offsetBy(dx: dx, dy: dy); return }
            var left = initialCrop.minX, right = initialCrop.maxX, top = initialCrop.minY, bottom = initialCrop.maxY
            let minimum = 1/document.pixelScale
            if [0,6,7].contains(handle) { left = min(right-minimum, left+dx) }
            if [2,3,4].contains(handle) { right = max(left+minimum, right+dx) }
            if [0,1,2].contains(handle) { top = min(bottom-minimum, top+dy) }
            if [4,5,6].contains(handle) { bottom = max(top+minimum, bottom+dy) }
            document.cropRect = CGRect(x: left, y: top, width: right-left, height: bottom-top)
            return
        }
        guard var mark = draft else { return }
        p.x = min(size.width, max(0, p.x))
        p.y = min(size.height, max(0, p.y))
        if let original {
            if let handle, let arrow = ArrowGeometry(original, imageSize: size) {
                if handle == 1 { mark.bend = arrow.bend(toward: p) }
                else {
                    let other = handle == 0 ? arrow.end : arrow.start
                    if hypot(other.x-p.x, other.y-p.y) > 2 { mark.points[handle == 0 ? 0 : mark.points.count-1] = p }
                }
            } else {
                mark = original.translated(by: CGPoint(x: p.x-start.x, y: p.y-start.y))
                if mark.tool == .guide, let position = mark.points.first { mark = GuideGeometry.positioned(mark, at: position, imageSize: size) }
            }
        } else {
            switch mark.tool {
            case .guide: mark = GuideGeometry.positioned(mark, at: p, imageSize: size)
            case .pen: mark.points.append(p)
            case .rectangle, .ellipse, .arrow:
                if constrainShape && mark.tool != .arrow {
                    let dx = p.x-start.x, dy = p.y-start.y
                    let side = min(max(abs(dx),abs(dy)), dx >= 0 ? size.width-start.x : start.x, dy >= 0 ? size.height-start.y : start.y)
                    p = CGPoint(x: start.x+(dx >= 0 ? side : -side), y: start.y+(dy >= 0 ? side : -side))
                }
                mark.points = [start,p]
            default: break
            }
        }
        draft = mark
        setNeedsDisplay()
    }
    fileprivate func continueStroke(_ touches: Set<UITouch>, event: UIEvent) {
        guard let touch = drawingTouch, touches.contains(touch) else { return }
        if draft?.tool == .pen && original == nil {
            for sample in event.coalescedTouches(for: touch) ?? [touch] { move(to: sample.location(in: self)) }
        } else { move(to: touch.location(in: self)) }
    }
    fileprivate func finishStroke(_ touches: Set<UITouch>) {
        guard let touch = drawingTouch, touches.contains(touch) else { return }
        defer { clearDrag(); setNeedsDisplay() }
        let location = touch.location(in: self)
        if let start {
            let end = imagePoint(location)
            let distance = hypot(end.x-start.x, end.y-start.y) * scale
            if let footer, footer.bounds.contains(start) {
                if distance < 8 && footer.bounds.contains(end) { editNote() }
                return
            }
            if distance > 1 { move(to: location) }
        }
        guard let mark = draft else { return }
        if let original {
            if mark.points != original.points || mark.bend != original.bend {
                document.commit(document.marks.map { $0.id == mark.id ? mark : $0 })
            } else if touch.tapCount > 1 && mark.tool == .text { editText(mark) }
        } else if mark.tool == .text {
            editText(mark)
        } else {
            if [.arrow,.rectangle,.ellipse].contains(mark.tool) {
                guard let a = mark.points.first, let b = mark.points.last, hypot(a.x-b.x,a.y-b.y)*scale > 3 else { return }
                if mark.tool != .arrow && (a.x == b.x || a.y == b.y) { return }
            }
            document.commit(document.marks + [mark])
            document.selected = mark.id
        }
    }
}
