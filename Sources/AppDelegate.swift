import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let region = RegionWindow()
    private let panel = ControlPanel()
    private let picker = AreaPicker()
    private let store = FrameStore()
    private let recorder = Recorder()
    private var editor: FrameEditor!
    private var busy = false
    private var hitFrameLimit = false
    private var restoreEditor = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.applicationIconImage = AppIcon.image()
        buildMenu()
        editor = FrameEditor(store: store)
        editor.onSave = { [weak self] in self?.saveGIF() }
        wire()
        store.onCount = { [weak self] count in
            self?.panel.setCount(count)
        }
        store.onLimit = { [weak self] in
            self?.hitFrameLimit = true
        }
        recorder.onFrame = { [weak self] image in
            self?.accept(image)
        }
        recorder.onRepeat = { [weak self] in
            self?.store.extendLast()
        }
        recorder.onStopped = { [weak self] message in
            self?.panel.setRecording(false)
            self?.region.setRecording(false)
            self?.panel.setStatus("录制中断：\(message)")
        }
        region.onGeometry = { [weak self] in
            self?.gluePanel()
        }
        region.orderFrontRegardless()
        gluePanel()
        panel.window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func wire() {
        panel.onSelectArea = { [weak self] in self?.selectArea() }
        panel.onRecord = { [weak self] in self?.toggleRecord() }
        panel.onStop = { [weak self] in self?.stopRecording() }
        panel.onShot = { [weak self] in self?.snapshot() }
        panel.onEdit = { [weak self] in self?.showEditor() }
        panel.onSave = { [weak self] in self?.saveGIF() }
    }

    private func gluePanel() {
        panel.place(near: region.frame)
    }

    private func accept(_ image: CGImage) {
        store.fps = panel.fps
        store.append(image: image)
        if hitFrameLimit {
            hitFrameLimit = false
            Task { await self.finishRecording(openEditor: true, status: "已经录了 \(self.store.maxFrames) 帧，先停下。可以删掉不要的再继续。") }
        }
    }

    @objc func selectArea() {
        guard !recorder.isRecording, !busy else { return }
        restoreEditor = editor.window.isVisible
        region.orderOut(nil)
        panel.window.orderOut(nil)
        if restoreEditor { editor.window.orderOut(nil) }
        picker.onSelect = { [weak self] rect in
            self?.applySelection(rect)
        }
        picker.onCancel = { [weak self] in
            self?.restoreChrome()
        }
        picker.begin()
    }

    private func applySelection(_ rect: CGRect) {
        let frame = rect.insetBy(dx: -RegionView.border, dy: -RegionView.border)
        region.setFrame(frame, display: true)
        region.regionView.needsDisplay = true
        restoreChrome()
    }

    private func restoreChrome() {
        region.orderFrontRegardless()
        gluePanel()
        panel.window.orderFrontRegardless()
        if restoreEditor {
            editor.show()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func toggleRecord() {
        if recorder.isRecording {
            Task { await self.finishRecording(openEditor: false, status: "已暂停。可以拖绿框换位置，再点「录制」会接到后面。") }
        } else {
            Task { await self.beginRecording() }
        }
    }

    @objc func stopRecording() {
        Task {
            let hadFrames = await self.finishRecording(openEditor: false, status: "已停止。")
            if hadFrames { self.showEditor() }
        }
    }

    @objc func snapshot() {
        Task { await self.takeSnapshot() }
    }

    @objc func showEditor() {
        editor.show()
    }

    @objc func saveGIF() {
        let frames = store.coalesced()
        guard !frames.isEmpty else {
            alert(title: "没有帧", text: "先录一段，或点「截一帧」。")
            return
        }
        let save = NSSavePanel()
        save.allowedContentTypes = [.gif]
        save.nameFieldStringValue = "capture.gif"
        save.canCreateDirectories = true
        save.prompt = "保存"
        guard save.runModal() == .OK, let url = save.url else { return }
        panel.setBusy(true)
        panel.setStatus("正在保存 GIF…")
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try GIFWriter.write(frames, to: url)
                DispatchQueue.main.async {
                    self.panel.setBusy(false)
                    self.panel.setStatus("已保存 \(url.lastPathComponent)")
                }
            } catch {
                DispatchQueue.main.async {
                    self.panel.setBusy(false)
                    self.alert(title: "保存失败", text: error.localizedDescription)
                }
            }
        }
    }

    @objc func clearFrames() {
        guard !store.frames.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "清空全部帧？"
        alert.informativeText = "这一段录制会丢掉。"
        alert.addButton(withTitle: "清空")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        store.clear()
        panel.setStatus("已清空。")
    }

    @objc func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "GIFS",
            .applicationVersion: "1.0",
            .credits: NSAttributedString(string: "录屏 GIF 工具。把绿框套住要录的区域。")
        ])
    }

    private func beginRecording() async {
        guard !busy else { return }
        guard ensurePermission() else { return }
        let rect = region.interiorRect
        guard let screen = NSScreen.containing(rect) else {
            alert(title: "找不到屏幕", text: "把绿框移回屏幕里再录。")
            return
        }
        busy = true
        panel.setBusy(true)
        let clipped = rect.intersection(screen.frame)
        let scale = pixelScale(for: screen, rect: clipped)
        let local = Recorder.displayRect(clipped, on: screen)
        let displayID = screen.displayID
        let fps = panel.fps
        let showsCursor = panel.showsCursor
        let excluding = windowIDs()
        do {
            try await recorder.start(
                localRect: local,
                displayID: displayID,
                scale: scale,
                fps: fps,
                showsCursor: showsCursor,
                excluding: excluding
            )
            store.fps = panel.fps
            region.setRecording(true)
            panel.setRecording(true)
        } catch {
            panel.setStatus("没录上：\(error.localizedDescription)")
            alert(title: "无法录制", text: error.localizedDescription + "\n如果刚刚才允许屏幕录制，退出 GIFS 再打开一次。")
        }
        busy = false
        panel.setBusy(false)
    }

    private func finishRecording(openEditor: Bool, status: String) async -> Bool {
        await recorder.stop()
        region.setRecording(false)
        panel.setRecording(false)
        panel.setStatus(status)
        if openEditor, !store.frames.isEmpty {
            showEditor()
        }
        return !store.frames.isEmpty
    }

    private func takeSnapshot() async {
        guard !busy, !recorder.isRecording else { return }
        guard ensurePermission() else { return }
        let rect = region.interiorRect
        guard let screen = NSScreen.containing(rect) else { return }
        busy = true
        panel.setBusy(true)
        let clipped = rect.intersection(screen.frame)
        let local = Recorder.displayRect(clipped, on: screen)
        let displayID = screen.displayID
        let scale = pixelScale(for: screen, rect: clipped)
        let showsCursor = panel.showsCursor
        let excluding = windowIDs()
        do {
            let image = try await recorder.captureStill(
                localRect: local,
                displayID: displayID,
                scale: scale,
                showsCursor: showsCursor,
                excluding: excluding
            )
            store.fps = panel.fps
            store.append(image: image)
            panel.setStatus("已截一帧。")
        } catch {
            alert(title: "截帧失败", text: error.localizedDescription)
        }
        busy = false
        panel.setBusy(false)
    }

    private func pixelScale(for screen: NSScreen, rect: CGRect) -> CGFloat {
        guard panel.highDefinition else { return 1 }
        let raw = screen.backingScaleFactor
        let longest = max(rect.width, rect.height) * raw
        let cap: CGFloat = 1280
        if longest > cap { return raw * cap / longest }
        return raw
    }

    private func windowIDs() -> [CGWindowID] {
        [region, panel.window, editor.window].map { CGWindowID($0.windowNumber) }
    }

    private func ensurePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        if CGRequestScreenCaptureAccess() { return true }
        let alert = NSAlert()
        alert.messageText = "需要屏幕录制权限"
        alert.informativeText = "在「系统设置 → 隐私与安全性 → 屏幕录制」里打开 GIFS，然后重新打开这个程序。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        }
        return false
    }

    private func alert(title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func buildMenu() {
        let main = NSMenu()
        let appMenu = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)
        let about = appMenu.addItem(withTitle: "关于 GIFS", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 GIFS", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileMenu = NSMenu(title: "文件")
        let fileItem = NSMenuItem()
        fileItem.submenu = fileMenu
        main.addItem(fileItem)
        menuItem(fileMenu, "保存 GIF", #selector(saveGIF), "s")
        menuItem(fileMenu, "编辑帧", #selector(showEditor), "e")
        menuItem(fileMenu, "清空", #selector(clearFrames), "")

        let recMenu = NSMenu(title: "录制")
        let recItem = NSMenuItem()
        recItem.submenu = recMenu
        main.addItem(recItem)
        menuItem(recMenu, "框选区域", #selector(selectArea), "u")
        menuItem(recMenu, "开始 / 暂停", #selector(toggleRecord), "r")
        menuItem(recMenu, "停止", #selector(stopRecording), ".")
        menuItem(recMenu, "截一帧", #selector(snapshot), "t")

        NSApp.mainMenu = main
    }

    private func menuItem(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String) {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.target = self
    }
}

enum AppIcon {
    static func image() -> NSImage {
        let size = NSSize(width: 256, height: 256)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(calibratedRed: 0.11, green: 0.13, blue: 0.15, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8), xRadius: 56, yRadius: 56).fill()
        NSColor.systemGreen.setStroke()
        let frame = NSBezierPath(roundedRect: NSRect(x: 58, y: 78, width: 140, height: 100), xRadius: 8, yRadius: 8)
        frame.lineWidth = 12
        frame.stroke()
        NSColor.systemRed.setFill()
        NSBezierPath(ovalIn: NSRect(x: 108, y: 108, width: 40, height: 40)).fill()
        image.unlockFocus()
        image.isTemplate = false
        return image
    }
}
