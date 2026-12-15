import Foundation

/// Fast lookup-table sRGB (0xAARRGGBB) -> OpenCV-scaled CIE LAB (0..255) & luma converter.
enum CieLabConverter {
    private static let srgbToLinear: [Float] = (0..<256).map { i in
        let c = Double(i) / 255.0
        return c <= 0.04045 ? Float(c / 12.92) : Float(pow((c + 0.055) / 1.055, 2.4))
    }

    private static let fLutSize = 4096
    private static let fLut: [Float] = (0...fLutSize).map { i in
        let t = Double(i) / Double(fLutSize)
        return t > 0.008856 ? Float(cbrt(t)) : Float(7.787 * t + 16.0 / 116.0)
    }

    private static func f(_ t: Float) -> Float {
        if t <= 0 { return 16.0 / 116.0 }
        if t >= 1 { return Float(cbrt(Double(t))) }
        let idx = max(0, min(fLutSize, Int(t * Float(fLutSize))))
        return fLut[idx]
    }

    static func rgbToLab(_ argb: UInt32, out: inout [Float], offset: Int) {
        let r = srgbToLinear[Int((argb >> 16) & 0xFF)]
        let g = srgbToLinear[Int((argb >> 8) & 0xFF)]
        let b = srgbToLinear[Int(argb & 0xFF)]

        let x = (0.412453 * r + 0.357580 * g + 0.180423 * b) / 0.950456
        let y = 0.212671 * r + 0.715160 * g + 0.072169 * b
        let z = (0.019334 * r + 0.119193 * g + 0.950227 * b) / 1.088754

        let fx = f(x)
        let fy = f(y)
        let fz = f(z)

        let lStar = y > 0.008856 ? (116.0 * fy - 16.0) : (903.3 * y)
        let aStar = 500.0 * (fx - fy)
        let bStar = 200.0 * (fy - fz)

        out[offset] = max(0, min(255, lStar * (255.0 / 100.0)))
        out[offset + 1] = max(0, min(255, aStar + 128.0))
        out[offset + 2] = max(0, min(255, bStar + 128.0))
    }

    static func rgbToLuma(_ argb: UInt32) -> Float {
        let r = Float((argb >> 16) & 0xFF)
        let g = Float((argb >> 8) & 0xFF)
        let b = Float(argb & 0xFF)
        return (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
    }
}
