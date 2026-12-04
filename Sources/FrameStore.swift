import CoreGraphics
import Foundation

struct GifFrame {
    var image: CGImage
    var delay: Double
}

final class FrameStore {
    private(set) var frames: [GifFrame] = []
    var fps: Int = 10
    var onCount: ((Int) -> Void)?
    var onLimit: (() -> Void)?
    var onChange: (() -> Void)?

    let maxFrames = 400

    var defaultDelay: Double { 1.0 / Double(max(fps, 1)) }

    func append(image: CGImage) {
        if frames.count >= maxFrames {
            onLimit?()
            return
        }
        frames.append(GifFrame(image: image, delay: defaultDelay))
        onCount?(frames.count)
        onChange?()
    }

    func extendLast() {
        guard let index = frames.indices.last else { return }
        let step = defaultDelay
        if frames[index].delay + step <= 5 {
            frames[index].delay += step
            return
        }
        guard frames.count < maxFrames else { return }
        frames.append(GifFrame(image: frames[index].image, delay: step))
        onCount?(frames.count)
        onChange?()
    }

    func remove(at index: Int) {
        guard frames.indices.contains(index) else { return }
        frames.remove(at: index)
        onCount?(frames.count)
        onChange?()
    }

    func clear() {
        frames.removeAll()
        onCount?(0)
        onChange?()
    }

    func setDelay(_ delay: Double, at index: Int) {
        guard frames.indices.contains(index) else { return }
        frames[index].delay = min(2, max(0.02, delay))
    }

    func setDelayAll(_ delay: Double) {
        let value = min(2, max(0.02, delay))
        for index in frames.indices {
            frames[index].delay = value
        }
        onChange?()
    }

    func replaceImage(_ image: CGImage, at index: Int) {
        guard frames.indices.contains(index) else { return }
        frames[index].image = image
        onChange?()
    }

    func coalesced() -> [GifFrame] {
        var result: [GifFrame] = []
        for frame in frames {
            if let last = result.indices.last, result[last].image === frame.image {
                result[last].delay += frame.delay
            } else {
                result.append(frame)
            }
        }
        return result
    }
}
