import AppKit

final class RegionWindow: NSWindow {
    let regionView = RegionView()
    var onGeometry: (() -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        sharingType = .none
        isMovable = false
        contentView = regionView
        regionView.frame = contentLayoutRect
        regionView.autoresizingMask = [.width, .height]
        regionView.onGeometry = { [weak self] in self?.onGeometry?() }
        if let screen = NSScreen.preferred?.visibleFrame {
            let size = NSSize(width: 480, height: 300)
            setFrame(NSRect(
                x: screen.midX - size.width / 2,
                y: screen.midY - size.height / 2,
                width: size.width,
                height: size.height
            ), display: false)
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    var interiorRect: CGRect {
        frame.insetBy(dx: RegionView.border, dy: RegionView.border)
    }

    func setRecording(_ recording: Bool) {
        regionView.isRecording = recording
        regionView.needsDisplay = true
    }
}

final class RegionView: NSView {
    static let border: CGFloat = 10
    static let hit: CGFloat = 18
    static let radius: CGFloat = 8

    var isRecording = false
    var onGeometry: (() -> Void)?

    private let minSize = NSSize(width: 160, height: 120)
    private var dragHandle: Handle = .move
    private var dragStartMouse = NSPoint.zero
    private var dragStartFrame = NSRect.zero
    private var isAdjusting = false

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard super.hitTest(point) != nil else { return nil }
        let local = convert(point, from: superview)
        if bounds.insetBy(dx: Self.hit, dy: Self.hit).contains(local) {
            return nil
        }
        return self
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        bounds.fill()

        let accent = isRecording
            ? NSColor.systemRed
            : NSColor(srgbRed: 0.42, green: 0.93, blue: 0.62, alpha: 1)
        let stroke = isRecording ? NSColor.systemRed : NSColor.white.withAlphaComponent(0.94)
        let line = framePath()

        NSColor.black.withAlphaComponent(0.45).setStroke()
        line.lineWidth = 5
        line.stroke()

        stroke.setStroke()
        line.lineWidth = 1.75
        line.lineCapStyle = .round
        line.stroke()

        drawBrackets(accent)

        if isAdjusting {
            drawSizePill()
        } else if isRecording {
            drawLiveDot(on: line.bounds)
        }
    }

    override func resetCursorRects() {
        let h = Self.hit
        guard bounds.width > h * 2, bounds.height > h * 2 else { return }
        let open = NSCursor.openHand
        addCursorRect(NSRect(x: h, y: bounds.maxY - h, width: bounds.width - h * 2, height: h), cursor: open)
        addCursorRect(NSRect(x: h, y: 0, width: bounds.width - h * 2, height: h), cursor: open)
        addCursorRect(NSRect(x: 0, y: h, width: h, height: bounds.height - h * 2), cursor: open)
        addCursorRect(NSRect(x: bounds.maxX - h, y: h, width: h, height: bounds.height - h * 2), cursor: open)
        addCursorRect(corner(.nw), cursor: resizeCursor(.nw))
        addCursorRect(corner(.ne), cursor: resizeCursor(.ne))
        addCursorRect(corner(.sw), cursor: resizeCursor(.sw))
        addCursorRect(corner(.se), cursor: resizeCursor(.se))
    }

    override func mouseDown(with event: NSEvent) {
        guard !isRecording, let window else { return }
        dragHandle = handle(at: convert(event.locationInWindow, from: nil))
        dragStartMouse = NSEvent.mouseLocation
        dragStartFrame = window.frame
        isAdjusting = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isRecording, let window else { return }
        let mouse = NSEvent.mouseLocation
        let dx = mouse.x - dragStartMouse.x
        let dy = mouse.y - dragStartMouse.y
        let start = dragStartFrame
        var frame = start
        switch dragHandle {
        case .move:
            frame.origin.x += dx
            frame.origin.y += dy
        case .ne:
            frame.size.width = max(minSize.width, start.width + dx)
            frame.size.height = max(minSize.height, start.height + dy)
        case .nw:
            frame.size.width = max(minSize.width, start.width - dx)
            frame.size.height = max(minSize.height, start.height + dy)
            frame.origin.x = start.maxX - frame.width
        case .se:
            frame.size.width = max(minSize.width, start.width + dx)
            frame.size.height = max(minSize.height, start.height - dy)
            frame.origin.y = start.maxY - frame.height
        case .sw:
            frame.size.width = max(minSize.width, start.width - dx)
            frame.size.height = max(minSize.height, start.height - dy)
            frame.origin.x = start.maxX - frame.width
            frame.origin.y = start.maxY - frame.height
        }
        window.setFrame(frame, display: true)
        needsDisplay = true
        onGeometry?()
    }

    override func mouseUp(with event: NSEvent) {
        isAdjusting = false
        needsDisplay = true
        onGeometry?()
    }

    private func framePath() -> NSBezierPath {
        let stroke: CGFloat = 1.75
        let inset = Self.border + stroke / 2
        let rect = bounds.insetBy(dx: inset, dy: inset)
        return NSBezierPath(roundedRect: rect, xRadius: Self.radius, yRadius: Self.radius)
    }

    private func drawBrackets(_ color: NSColor) {
        let rect = bounds.insetBy(dx: Self.border, dy: Self.border)
        let length: CGFloat = 16
        let corners: [(NSPoint, CGFloat, CGFloat)] = [
            (NSPoint(x: rect.minX, y: rect.maxY), 1, -1),
            (NSPoint(x: rect.maxX, y: rect.maxY), -1, -1),
            (NSPoint(x: rect.minX, y: rect.minY), 1, 1),
            (NSPoint(x: rect.maxX, y: rect.minY), -1, 1)
        ]
        color.setStroke()
        for (origin, xSign, ySign) in corners {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: origin.x + xSign * length, y: origin.y))
            path.line(to: origin)
            path.line(to: NSPoint(x: origin.x, y: origin.y + ySign * length))
            path.lineWidth = 3
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
    }

    private func drawSizePill() {
        let rect = bounds.insetBy(dx: Self.border, dy: Self.border)
        let text = "\(Int(rect.width.rounded())) × \(Int(rect.height.rounded()))" as NSString
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let textSize = text.size(withAttributes: attrs)
        let pill = NSRect(
            x: bounds.midX - textSize.width / 2 - 8,
            y: rect.maxY - textSize.height - 14,
            width: textSize.width + 16,
            height: textSize.height + 6
        )
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        text.draw(
            at: NSPoint(x: pill.midX - textSize.width / 2, y: pill.midY - textSize.height / 2),
            withAttributes: attrs
        )
    }

    private func drawLiveDot(on rect: NSRect) {
        let dot = NSRect(x: bounds.midX - 4, y: rect.maxY - 4, width: 8, height: 8)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: dot.insetBy(dx: -1.5, dy: -1.5)).fill()
        NSColor.systemRed.setFill()
        NSBezierPath(ovalIn: dot).fill()
    }

    private func corner(_ handle: Handle) -> NSRect {
        let s: CGFloat = 26
        switch handle {
        case .nw: return NSRect(x: 0, y: bounds.maxY - s, width: s, height: s)
        case .ne: return NSRect(x: bounds.maxX - s, y: bounds.maxY - s, width: s, height: s)
        case .sw: return NSRect(x: 0, y: 0, width: s, height: s)
        case .se: return NSRect(x: bounds.maxX - s, y: 0, width: s, height: s)
        case .move: return .zero
        }
    }

    private func handle(at point: NSPoint) -> Handle {
        for item in [Handle.nw, .ne, .sw, .se] where corner(item).contains(point) {
            return item
        }
        return .move
    }

    private func resizeCursor(_ handle: Handle) -> NSCursor {
        guard #available(macOS 15.0, *) else { return .crosshair }
        let position: NSCursor.FrameResizePosition
        switch handle {
        case .nw: position = .topLeft
        case .ne: position = .topRight
        case .sw: position = .bottomLeft
        case .se: position = .bottomRight
        case .move: return .openHand
        }
        return .frameResize(position: position, directions: .all)
    }
}

private enum Handle {
    case move, nw, ne, sw, se
}
