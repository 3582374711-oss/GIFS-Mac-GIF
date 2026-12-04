import AppKit

@MainActor
final class AreaPicker {
    var onSelect: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?

    private var windows: [ShieldWindow] = []
    private var keyMonitor: Any?
    private var pushedCursor = false
    private var ending = false

    func begin() {
        end()
        ending = false
        guard !NSScreen.screens.isEmpty else { return }

        var created: [ShieldWindow] = []
        for screen in NSScreen.screens {
            let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.screenFrame = screen.frame
            view.onComplete = { [weak self] rect in
                self?.finish(selecting: rect)
            }
            view.onCancel = { [weak self] in
                self?.finish(selecting: nil)
            }
            let window = ShieldWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.sharingType = .none
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = false
            window.isMovable = false
            window.animationBehavior = .none
            window.contentView = view
            window.onEscape = { [weak self] in self?.finish(selecting: nil) }
            window.setFrame(screen.frame, display: true)
            view.frame = NSRect(origin: .zero, size: window.frame.size)
            created.append(window)
        }
        windows = created

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.finish(selecting: nil)
                return nil
            }
            return event
        }

        NSApp.activate(ignoringOtherApps: true)
        for window in windows {
            window.orderFrontRegardless()
        }
        let mouse = NSEvent.mouseLocation
        let keyWindow = windows.first { $0.frame.contains(mouse) } ?? windows.first { $0.screen?.isBuiltIn == true } ?? windows.first
        keyWindow?.makeKeyAndOrderFront(nil)
        NSCursor.crosshair.push()
        pushedCursor = true
        for window in windows {
            if let view = window.contentView {
                window.invalidateCursorRects(for: view)
            }
        }
    }

    private func finish(selecting rect: CGRect?) {
        guard !ending else { return }
        ending = true
        let select = onSelect
        let cancel = onCancel
        end()
        if let rect {
            select?(rect)
        } else {
            cancel?()
        }
    }

    private func end() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        let closing = windows
        windows = []
        for window in closing {
            window.orderOut(nil)
        }
        if !closing.isEmpty {
            DispatchQueue.main.async { _ = closing }
        }
        if pushedCursor {
            NSCursor.pop()
            pushedCursor = false
        }
    }
}

private final class ShieldWindow: NSWindow {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscape?()
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

private final class SelectionView: NSView {
    var onComplete: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    var screenFrame = CGRect.zero

    private var anchor = NSPoint.zero
    private var current = NSPoint.zero
    private var dragging = false
    private var finished = false

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    func cancel() {
        guard !finished else { return }
        finished = true
        onCancel?()
    }

    override func draw(_ dirtyRect: NSRect) {
        let hole = dragging ? selection : .zero
        let shade = NSBezierPath(rect: bounds)
        if hole.width > 1, hole.height > 1 {
            shade.append(NSBezierPath(rect: hole))
            shade.windingRule = .evenOdd
        }
        NSColor(srgbRed: 0.12, green: 0.12, blue: 0.12, alpha: 0.45).setFill()
        shade.fill()

        guard hole.width > 1, hole.height > 1 else {
            drawHint()
            return
        }

        NSColor.black.withAlphaComponent(0.45).setStroke()
        let border = NSBezierPath(rect: hole.insetBy(dx: -0.5, dy: -0.5))
        border.lineWidth = 3
        border.stroke()
        NSColor.white.setStroke()
        let line = NSBezierPath(rect: hole)
        line.lineWidth = 1.5
        line.stroke()
        drawSize(of: hole)
    }

    override func mouseDown(with event: NSEvent) {
        guard !finished else { return }
        if event.buttonNumber == 1 {
            cancel()
            return
        }
        anchor = clamped(convert(event.locationInWindow, from: nil))
        current = anchor
        dragging = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragging, !finished else { return }
        current = clamped(convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard dragging, !finished else { return }
        current = clamped(convert(event.locationInWindow, from: nil))
        dragging = false
        let rect = selection
        finished = true
        guard rect.width >= 24, rect.height >= 24 else {
            onCancel?()
            return
        }
        let frame = screenFrame == .zero ? (window?.frame ?? .zero) : screenFrame
        onComplete?(NSRect(
            x: frame.minX + rect.minX,
            y: frame.minY + rect.minY,
            width: rect.width,
            height: rect.height
        ))
    }

    private func clamped(_ point: NSPoint) -> NSPoint {
        NSPoint(
            x: min(max(point.x, 0), bounds.width),
            y: min(max(point.y, 0), bounds.height)
        )
    }

    private var selection: NSRect {
        NSRect(
            x: min(anchor.x, current.x),
            y: min(anchor.y, current.y),
            width: abs(current.x - anchor.x),
            height: abs(current.y - anchor.y)
        )
    }

    private func drawHint() {
        let text = "按住拖动选择区域    Esc 取消" as NSString
        let font = NSFont.systemFont(ofSize: 15, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let size = text.size(withAttributes: attrs)
        let pill = NSRect(
            x: bounds.midX - size.width / 2 - 14,
            y: bounds.midY - size.height / 2 - 6,
            width: size.width + 28,
            height: size.height + 12
        )
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        text.draw(
            at: NSPoint(x: pill.midX - size.width / 2, y: pill.midY - size.height / 2),
            withAttributes: attrs
        )
    }

    private func drawSize(of rect: NSRect) {
        let text = "\(Int(rect.width.rounded())) × \(Int(rect.height.rounded()))" as NSString
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let size = text.size(withAttributes: attrs)
        var pill = NSRect(
            x: rect.midX - size.width / 2 - 8,
            y: rect.maxY + 8,
            width: size.width + 16,
            height: size.height + 6
        )
        if pill.maxY > bounds.maxY - 8 {
            pill.origin.y = rect.minY + 8
        }
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        text.draw(
            at: NSPoint(x: pill.midX - size.width / 2, y: pill.midY - size.height / 2),
            withAttributes: attrs
        )
    }
}
