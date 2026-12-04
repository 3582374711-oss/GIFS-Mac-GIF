import AppKit

final class FrameEditor: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let store: FrameStore
    private let preview = NSImageView()
    private let emptyLabel = NSTextField(labelWithString: "还没有帧。先录一段，或点「截一帧」。")
    private let indexLabel = NSTextField(labelWithString: "0 / 0")
    private let delayLabel = NSTextField(labelWithString: "0.10 秒")
    private let stepper = NSStepper()
    private let textField = NSTextField(string: "")
    private let thumbStack = NSStackView()
    private let scroll = NSScrollView()
    private var buttons: [NSButton] = []
    private var selection = 0
    private var timer: Timer?
    private var keyMonitor: Any?
    var onSave: (() -> Void)?

    init(store: FrameStore) {
        self.store = store
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "GIFS 帧"
        window.level = .floating
        window.sharingType = .none
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 640, height: 420)
        window.delegate = self
        build()
        store.onChange = { [weak self] in
            guard let self, self.window.isVisible else { return }
            self.reloadKeepingSelection()
        }
    }

    func show() {
        if window.screen == nil, let screen = NSScreen.main?.visibleFrame {
            window.setFrame(NSRect(x: screen.midX - 380, y: screen.midY - 260, width: 760, height: 520), display: false)
        }
        reloadKeepingSelection()
        window.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        stopPlayback()
        window.orderOut(nil)
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if self.textField.currentEditor() != nil { return event }
            if event.keyCode == 51 || event.keyCode == 117 {
                self.deleteSelected()
                return nil
            }
            if event.keyCode == 123 {
                self.stepSelection(-1)
                return nil
            }
            if event.keyCode == 124 {
                self.stepSelection(1)
                return nil
            }
            return event
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        removeKeyMonitor()
    }

    private func build() {
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.imageAlignment = .alignCenter
        preview.wantsLayer = true
        preview.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        preview.layer?.cornerRadius = 8

        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center

        stepper.minValue = 0.02
        stepper.maxValue = 2
        stepper.increment = 0.02
        stepper.valueWraps = false
        stepper.target = self
        stepper.action = #selector(delayChanged)

        textField.placeholderString = "给这一帧加文字"
        textField.font = NSFont.systemFont(ofSize: 13)

        let prev = button("上一帧", #selector(prevFrame))
        let next = button("下一帧", #selector(nextFrame))
        let play = button("播放", #selector(togglePlay))
        play.tag = 1
        let delete = button("删除", #selector(deleteSelected))
        let clear = button("清空", #selector(clearAll))
        let applyAll = button("延迟应用到全部", #selector(applyDelayAll))
        let addText = button("加文字", #selector(addText))
        let save = button("保存 GIF", #selector(save))

        indexLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        delayLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)

        let nav = NSStackView(views: [prev, indexLabel, next, delayLabel, stepper, applyAll])
        nav.orientation = .horizontal
        nav.spacing = 8
        nav.alignment = .centerY

        let tools = NSStackView(views: [play, delete, clear, textField, addText, NSView(), save])
        tools.orientation = .horizontal
        tools.spacing = 8
        tools.alignment = .centerY

        thumbStack.orientation = .horizontal
        thumbStack.alignment = .centerY
        thumbStack.spacing = 6
        thumbStack.edgeInsets = NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = false
        scroll.drawsBackground = false
        scroll.documentView = thumbStack
        thumbStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            thumbStack.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            thumbStack.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            thumbStack.bottomAnchor.constraint(equalTo: scroll.contentView.bottomAnchor),
            thumbStack.heightAnchor.constraint(equalTo: scroll.contentView.heightAnchor)
        ])

        let root = NSStackView(views: [preview, emptyLabel, nav, tools, scroll])
        root.orientation = .vertical
        root.spacing = 8
        root.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false
        preview.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.widthAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true

        guard let content = window.contentView else { return }
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            root.topAnchor.constraint(equalTo: content.topAnchor),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            preview.heightAnchor.constraint(equalToConstant: 280),
            scroll.heightAnchor.constraint(equalToConstant: 96)
        ])
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        return button
    }

    private func reloadKeepingSelection() {
        if store.frames.isEmpty {
            selection = 0
        } else {
            selection = min(selection, store.frames.count - 1)
        }
        rebuildThumbs()
        showSelection()
    }

    private func rebuildThumbs() {
        buttons.forEach { $0.removeFromSuperview() }
        buttons.removeAll()
        for index in store.frames.indices {
            let button = NSButton()
            button.bezelStyle = .shadowlessSquare
            button.isBordered = false
            button.imageScaling = .scaleProportionallyUpOrDown
            button.imagePosition = .imageOnly
            button.tag = index
            button.target = self
            button.action = #selector(thumbClicked(_:))
            button.wantsLayer = true
            button.layer?.cornerRadius = 4
            let image = store.frames[index].image
            let thumb = GIFWriter.thumbnail(from: image) ?? image
            button.image = NSImage(cgImage: thumb, size: NSSize(width: thumb.width, height: thumb.height))
            button.translatesAutoresizingMaskIntoConstraints = false
            let ratio = CGFloat(thumb.width) / CGFloat(max(thumb.height, 1))
            button.widthAnchor.constraint(equalToConstant: max(36, 72 * ratio)).isActive = true
            button.heightAnchor.constraint(equalToConstant: 76).isActive = true
            thumbStack.addArrangedSubview(button)
            buttons.append(button)
        }
        updateHighlight()
    }

    private func showSelection() {
        let count = store.frames.count
        emptyLabel.isHidden = count > 0
        preview.isHidden = count == 0
        indexLabel.stringValue = count == 0 ? "0 / 0" : "\(selection + 1) / \(count)"
        guard store.frames.indices.contains(selection) else {
            preview.image = nil
            delayLabel.stringValue = "0.10 秒"
            return
        }
        let frame = store.frames[selection]
        preview.image = NSImage(
            cgImage: frame.image,
            size: NSSize(width: frame.image.width, height: frame.image.height)
        )
        delayLabel.stringValue = String(format: "%.2f 秒", frame.delay)
        stepper.doubleValue = frame.delay
        updateHighlight()
    }

    private func updateHighlight() {
        for (index, button) in buttons.enumerated() {
            let selected = index == selection
            button.layer?.borderWidth = selected ? 3 : 0
            button.layer?.borderColor = NSColor.controlAccentColor.cgColor
        }
    }

    private func stepSelection(_ delta: Int) {
        guard !store.frames.isEmpty else { return }
        selection = (selection + delta + store.frames.count) % store.frames.count
        showSelection()
        scrollThumbIntoView()
    }

    private func scrollThumbIntoView() {
        guard buttons.indices.contains(selection) else { return }
        buttons[selection].scrollToVisible(buttons[selection].bounds)
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    @objc private func thumbClicked(_ sender: NSButton) {
        selection = sender.tag
        showSelection()
    }

    @objc private func prevFrame() { stepSelection(-1) }
    @objc private func nextFrame() { stepSelection(1) }

    @objc private func delayChanged() {
        guard store.frames.indices.contains(selection) else { return }
        store.setDelay(stepper.doubleValue, at: selection)
        delayLabel.stringValue = String(format: "%.2f 秒", store.frames[selection].delay)
    }

    @objc private func applyDelayAll() {
        store.setDelayAll(stepper.doubleValue)
    }

    @objc private func togglePlay() {
        if timer != nil {
            stopPlayback()
        } else {
            guard !store.frames.isEmpty else { return }
            scheduleNext()
            if let play = window.contentView?.viewWithTag(1) as? NSButton {
                play.title = "停止播放"
            }
        }
    }

    private func scheduleNext() {
        guard store.frames.indices.contains(selection) else { return }
        let delay = store.frames[selection].delay
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.stepSelection(1)
            self.scheduleNext()
        }
    }

    private func stopPlayback() {
        timer?.invalidate()
        timer = nil
        if let play = window.contentView?.viewWithTag(1) as? NSButton {
            play.title = "播放"
        }
    }

    @objc private func deleteSelected() {
        guard store.frames.indices.contains(selection) else { return }
        stopPlayback()
        store.remove(at: selection)
    }

    @objc private func clearAll() {
        guard !store.frames.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "清空全部帧？"
        alert.informativeText = "这一段录制会丢掉。"
        alert.addButton(withTitle: "清空")
        alert.addButton(withTitle: "取消")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        stopPlayback()
        store.clear()
    }

    @objc private func addText() {
        guard store.frames.indices.contains(selection) else { return }
        guard let image = GIFWriter.addingText(textField.stringValue, to: store.frames[selection].image) else { return }
        store.replaceImage(image, at: selection)
        textField.stringValue = ""
    }

    @objc private func save() { onSave?() }
}
