import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum GIFWriter {
    static func write(_ frames: [GifFrame], to url: URL) throws {
        guard !frames.isEmpty else { throw GIFError.empty }
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
            throw GIFError.destination
        }
        CGImageDestinationSetProperties(dest, [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ]
        ] as CFDictionary)
        for frame in frames {
            let props = [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: frame.delay,
                    kCGImagePropertyGIFUnclampedDelayTime: frame.delay
                ]
            ] as CFDictionary
            CGImageDestinationAddImage(dest, frame.image, props)
        }
        if !CGImageDestinationFinalize(dest) {
            throw GIFError.finalize
        }
    }

    static func thumbnail(from image: CGImage, maxHeight: Int = 72) -> CGImage? {
        let aspect = Double(image.width) / Double(max(image.height, 1))
        let height = maxHeight
        let width = max(1, Int((Double(height) * aspect).rounded()))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    static func addingText(_ text: String, to image: CGImage) -> CGImage? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let width = image.width
        let height = image.height
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let fontSize = max(18, CGFloat(height) / 12)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: fontSize),
            .foregroundColor: NSColor.white,
            .strokeColor: NSColor.black,
            .strokeWidth: -4,
            .paragraphStyle: paragraph
        ]
        let attributed = NSAttributedString(string: trimmed, attributes: attrs)
        let textSize = attributed.boundingRect(
            with: NSSize(width: CGFloat(width) - 16, height: CGFloat(height)),
            options: [.usesLineFragmentOrigin]
        ).size
        let textRect = CGRect(
            x: 8,
            y: 14,
            width: CGFloat(width) - 16,
            height: ceil(textSize.height) + 4
        )
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        attributed.draw(with: textRect, options: [.usesLineFragmentOrigin])
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}

enum GIFError: LocalizedError {
    case empty
    case destination
    case finalize

    var errorDescription: String? {
        switch self {
        case .empty: return "还没有可以保存的帧。"
        case .destination: return "创建 GIF 文件失败。"
        case .finalize: return "写入 GIF 失败。"
        }
    }
}
