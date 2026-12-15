import CoreGraphics
import UIKit

/// Converts UIImage / CGImage into 0xAARRGGBB [UInt32] pixel arrays matching little-endian ARM64.
enum ImagePixelBuffer {
    struct RawFrame {
        let pixels: [UInt32]
        let width: Int
        let height: Int
    }

    static func extract(from image: UIImage) -> RawFrame? {
        guard let cg = image.cgImage else { return nil }
        return extract(from: cg)
    }

    static func extract(from cgImage: CGImage) -> RawFrame? {
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0 else { return nil }

        var pixels = [UInt32](repeating: 0, count: w * h)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        let ok = pixels.withUnsafeMutableBytes { rawPtr -> Bool in
            guard let base = rawPtr.baseAddress else { return false }
            guard let ctx = CGContext(
                data: base,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else { return false }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? RawFrame(pixels: pixels, width: w, height: h) : nil
    }
}
