import AppKit
import CoreImage
import CoreMedia
import CoreVideo
import ScreenCaptureKit

enum RecorderError: LocalizedError {
    case noDisplay
    case emptyRegion

    var errorDescription: String? {
        switch self {
        case .noDisplay: return "找不到这块屏幕。"
        case .emptyRegion: return "选区太小。"
        }
    }
}

final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate {
    var onFrame: ((CGImage) -> Void)?
    var onRepeat: (() -> Void)?
    var onStopped: ((String) -> Void)?

    private let queue = DispatchQueue(label: "gifcam.capture")
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let state = CaptureState()
    private var lastFingerprint: Int?
    private(set) var isRecording = false

    func start(localRect: CGRect, displayID: CGDirectDisplayID, scale: CGFloat, fps: Int, showsCursor: Bool, excluding: [CGWindowID]) async throws {
        if localRect.width < 20 || localRect.height < 20 { throw RecorderError.emptyRegion }
        let (filter, config) = try await makeSession(
            localRect: localRect,
            displayID: displayID,
            scale: scale,
            fps: fps,
            showsCursor: showsCursor,
            excluding: excluding
        )
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        queue.sync { lastFingerprint = nil }
        try await stream.startCapture()
        setState { state in
            state.stream = stream
            state.fps = fps
            state.capturing = true
            state.lastSampleTime = 0
            state.isRecording = true
        }
    }

    func stop() async {
        let current: SCStream? = mutateState { state in
            state.capturing = false
            state.isRecording = false
            let current = state.stream
            state.stream = nil
            return current
        }
        guard let current else { return }
        try? await current.stopCapture()
    }

    func captureStill(localRect: CGRect, displayID: CGDirectDisplayID, scale: CGFloat, showsCursor: Bool, excluding: [CGWindowID]) async throws -> CGImage {
        if localRect.width < 20 || localRect.height < 20 { throw RecorderError.emptyRegion }
        let (filter, config) = try await makeSession(
            localRect: localRect,
            displayID: displayID,
            scale: scale,
            fps: 10,
            showsCursor: showsCursor,
            excluding: excluding
        )
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        let gate = mutateState { state -> (Bool, Double) in
            (state.capturing, 0.85 / Double(max(state.fps, 1)))
        }
        guard gate.0 else { return }

        let status = frameStatus(sampleBuffer)
        if status == .blank || status == .stopped || status == .suspended { return }

        let now = CACurrentMediaTime()
        let tooSoon = mutateState { state -> Bool in
            let soon = state.lastSampleTime > 0 && now - state.lastSampleTime < gate.1
            if !soon { state.lastSampleTime = now }
            return soon
        }
        if tooSoon { return }

        guard let buffer = sampleBuffer.imageBuffer else {
            if status == .idle { DispatchQueue.main.async { [weak self] in self?.onRepeat?() } }
            return
        }
        let fingerprint = fingerprint(of: buffer)
        if fingerprint == lastFingerprint {
            DispatchQueue.main.async { [weak self] in self?.onRepeat?() }
            return
        }
        lastFingerprint = fingerprint
        autoreleasepool {
            let ciImage = CIImage(cvPixelBuffer: buffer)
            guard let image = ciContext.createCGImage(
                ciImage,
                from: ciImage.extent,
                format: .RGBA8,
                colorSpace: CGColorSpaceCreateDeviceRGB()
            ) else { return }
            DispatchQueue.main.async { [weak self] in
                self?.onFrame?(image)
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        setState { state in
            state.capturing = false
            state.isRecording = false
            state.stream = nil
        }
        DispatchQueue.main.async { [weak self] in
            self?.onStopped?(error.localizedDescription)
        }
    }

    private func setState(_ body: (CaptureState) -> Void) {
        state.lock()
        body(state)
        let recording = state.isRecording
        state.unlock()
        isRecording = recording
    }

    private func mutateState<T>(_ body: (CaptureState) -> T) -> T {
        state.lock()
        let value = body(state)
        let recording = state.isRecording
        state.unlock()
        isRecording = recording
        return value
    }

    private func fingerprint(of buffer: CVPixelBuffer) -> Int {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return 0 }
        let height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let stepY = max(height / 24, 1)
        let stepX = max(rowBytes / 96, 4)
        var hash = height &* 31 &+ rowBytes
        var y = 0
        while y < height {
            let row = base.advanced(by: y * rowBytes)
            var x = 0
            while x + 3 < rowBytes {
                hash = hash &* 16777619 &+ Int(row.load(fromByteOffset: x, as: UInt32.self))
                x += stepX
            }
            y += stepY
        }
        return hash
    }

    private func makeSession(
        localRect: CGRect,
        displayID: CGDirectDisplayID,
        scale: CGFloat,
        fps: Int,
        showsCursor: Bool,
        excluding: [CGWindowID]
    ) async throws -> (SCContentFilter, SCStreamConfiguration) {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw RecorderError.noDisplay
        }
        let excludedWindows = content.windows.filter { excluding.contains($0.windowID) }
        let filter = SCContentFilter(display: display, excludingWindows: excludedWindows)
        let config = SCStreamConfiguration()
        config.sourceRect = localRect
        config.width = even(Int((localRect.width * scale).rounded()))
        config.height = even(Int((localRect.height * scale).rounded()))
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(fps, 1)))
        config.queueDepth = 3
        config.showsCursor = showsCursor
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.capturesAudio = false
        return (filter, config)
    }

    private func frameStatus(_ sampleBuffer: CMSampleBuffer) -> SCFrameStatus? {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int else { return nil }
        return SCFrameStatus(rawValue: raw)
    }

    private func even(_ value: Int) -> Int {
        max(2, value - (value % 2))
    }

    static func displayRect(_ rect: CGRect, on screen: NSScreen) -> CGRect {
        let screenFrame = screen.frame
        let x = rect.origin.x - screenFrame.origin.x
        let y = screenFrame.maxY - rect.maxY
        return CGRect(x: x, y: y, width: rect.width, height: rect.height)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? CGMainDisplayID()
    }

    var isBuiltIn: Bool {
        CGDisplayIsBuiltin(displayID) != 0
    }

    static var preferred: NSScreen? {
        screens.first { $0.isBuiltIn }
            ?? screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? main
    }

    static func containing(_ rect: CGRect) -> NSScreen? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return screens.first { $0.frame.contains(center) }
            ?? screens.max { a, b in
                a.frame.intersection(rect).area < b.frame.intersection(rect).area
            }
    }
}

private extension CGRect {
    var area: CGFloat { width * height }
}

private final class CaptureState: NSObject, @unchecked Sendable {
    let nsLock = NSLock()
    var stream: SCStream?
    var capturing = false
    var fps = 10
    var lastSampleTime: CFTimeInterval = 0
    var isRecording = false

    func lock() { nsLock.lock() }
    func unlock() { nsLock.unlock() }
}
