import AppKit

final class ControlPanel: NSObject, NSWindowDelegate {
    let window: NSWindow
    let selectButton = NSButton()
    let recordButton = NSButton()
    let stopButton = NSButton()
    let editButton = NSButton()
    let saveButton = NSButton()
    let moreButton = NSButton()
    let countLabel = NSTextField(labelWithString: "0")

    var onSelectArea: (() -> Void)?
    var onRecord: (() -> Void)?
    var onStop: (() -> Void)?
    var onShot: (() -> Void)?
    var onEdit: (() -> Void)?
    var onSave: (() -> Void)?

    private var fpsValue = 10
    private var cursorOn = true
    private var hdOn = true

    override init() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 44),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.sharingType = .none
        window.title = "GIFS"
        window.isMovable = false
        window.isReleasedWhenClosed = false
        window.delegate = self
        build()
    }

    var fps: Int { fpsValue }
    var showsCursor: Bool { cursorOn }
    var highDefinition: Bool { hdOn }

    func setRecording(_ recording: Bool) {
        style(recordButton, title: recording ? "暂停" : "录制", symbol: recording ? "pause.fill" : "record.circle", color: recording ? .systemOrange : .systemRed)
        selectButton.isEnabled = !recording
        stopButton.isEnabled = true
        saveButton.isEnabled = !recording
        moreButton.isEnabled = true
    }

    func setBusy(_ busy: Bool) {
        let recording = recordButton.title == "暂停"
        recordButton.isEnabled = !busy
        selectButton.isEnabled = !busy && !recording
        saveButton.isEnabled = !busy && !recording
    }

    func setCount(_ count: Int) {
        countLabel.stringValue = "\(count)"
    }

    func setStatus(_ text: String) {
        if text.contains("失败") || text.contains("中断") || text.contains("没录上") {
            window.contentView?.toolTip = text
        }
    }

    func place(near region: NSRect) {
        let size = window.frame.size
        guard let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        var origin = NSPoint(x: region.midX - size.width / 2, y: region.minY - size.height - 8)
        if origin.y < visible.minY {
            origin.y = region.maxY + 8
        }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        window.setFrameOrigin(origin)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { false }

    private func build() {
        style(recordButton, title: "录制", symbol: "record.circle", color: .systemRed)
        recordButton.target = self
        recordButton.action = #selector(record)

        configure(selectButton, symbol: "viewfinder", tip: "框选区域", action: #selector(selectArea))
        configure(stopButton, symbol: "stop.fill", tip: "停止", action: #selector(stop))
        configure(editButton, symbol: "film", tip: "编辑帧", action: #selector(edit))
        configure(saveButton, symbol: "square.and.arrow.down", tip: "保存 GIF", action: #selector(save))
        configure(moreButton, symbol: "ellipsis", tip: "帧率、光标、高清", action: #selector(showMore(_:)))

        countLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        countLabel.textColor = NSColor.white.withAlphaComponent(0.78)
        countLabel.alignment = .center
        countLabel.toolTip = "帧数"
        countLabel.setContentHuggingPriority(.required, for: .horizontal)

        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.widthAnchor.constraint(equalToConstant: 1).isActive = true
        divider.heightAnchor.constraint(equalToConstant: 14).isActive = true

        let stack = NSStackView(views: [selectButton, recordButton, stopButton, countLabel, divider, editButton, saveButton, moreButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 8)
        stack.setCustomSpacing(4, after: selectButton)
        stack.setCustomSpacing(8, after: recordButton)
        stack.setCustomSpacing(6, after: countLabel)
        stack.setCustomSpacing(6, after: divider)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let pill = PillBackground()
        window.contentView = pill
        pill.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: pill.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: pill.trailingAnchor),
            stack.topAnchor.constraint(equalTo: pill.topAnchor),
            stack.bottomAnchor.constraint(equalTo: pill.bottomAnchor)
        ])
        pill.layoutSubtreeIfNeeded()
        let fit = stack.fittingSize
        window.setContentSize(NSSize(width: ceil(fit.width), height: ceil(fit.height)))
        window.invalidateShadow()
    }

    private func configure(_ button: NSButton, symbol: String, tip: String, action: Selector) {
        button.image = symbolImage(symbol)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.isBordered = false
        button.toolTip = tip
        button.target = self
        button.action = action
        button.contentTintColor = NSColor.white.withAlphaComponent(0.92)
        button.setAccessibilityLabel(tip)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        button.heightAnchor.constraint(equalToConstant: 26).isActive = true
    }

    private func style(_ button: NSButton, title: String, symbol: String, color: NSColor) {
        button.image = symbolImage(symbol)
        button.imagePosition = .imageLeading
        button.imageScaling = .scaleProportionallyDown
        button.isBordered = false
        button.contentTintColor = color
        button.title = title
        button.toolTip = title
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: color,
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold)
        ])
    }

    private func symbolImage(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }

    private var isRecording: Bool { recordButton.title == "暂停" }

    @objc private func showMore(_ sender: NSButton) {
        let menu = NSMenu()
        let shot = menu.addItem(withTitle: "截一帧", action: #selector(shot), keyEquivalent: "")
        shot.target = self
        shot.isEnabled = !isRecording
        menu.addItem(.separator())

        let fpsMenu = NSMenu()
        for value in [5, 8, 10, 12, 15, 20, 25] {
            let item = fpsMenu.addItem(withTitle: "\(value) 帧/秒", action: #selector(pickFPS(_:)), keyEquivalent: "")
            item.target = self
            item.tag = value
            item.state = value == fpsValue ? .on : .off
            item.isEnabled = !isRecording
        }
        let fpsItem = NSMenuItem(title: "帧率", action: nil, keyEquivalent: "")
        fpsItem.submenu = fpsMenu
        menu.addItem(fpsItem)

        let cursor = menu.addItem(withTitle: "显示光标", action: #selector(toggleCursor), keyEquivalent: "")
        cursor.target = self
        cursor.state = cursorOn ? .on : .off
        cursor.isEnabled = !isRecording

        let hd = menu.addItem(withTitle: "高清", action: #selector(toggleHD), keyEquivalent: "")
        hd.target = self
        hd.state = hdOn ? .on : .off
        hd.isEnabled = !isRecording

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 6), in: sender)
    }

    @objc private func pickFPS(_ sender: NSMenuItem) {
        guard !isRecording else { return }
        fpsValue = sender.tag
    }

    @objc private func toggleCursor() {
        guard !isRecording else { return }
        cursorOn.toggle()
    }

    @objc private func toggleHD() {
        guard !isRecording else { return }
        hdOn.toggle()
    }

    @objc private func selectArea() { onSelectArea?() }
    @objc private func record() { onRecord?() }
    @objc private func stop() { onStop?() }
    @objc private func shot() { onShot?() }
    @objc private func edit() { onEdit?() }
    @objc private func save() { onSave?() }
}

private final class PillBackground: NSView {
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        NSColor.black.withAlphaComponent(0.78).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.16).setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}
