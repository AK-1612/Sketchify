import CoreImage
import CoreGraphics
import UIKit

/// Builds layered, direction-aware pigment strokes over lightly visible source color and paper.
enum ColoredPencilRenderer {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func render(source: CIImage, extent: CGRect, colored: Bool = false) throws -> CIImage {
        let outputWidth = max(1, Int(extent.width.rounded()))
        let outputHeight = max(1, Int(extent.height.rounded()))
        guard let sourceCG = context.createCGImage(source, from: extent) else {
            throw SketchifyError.processingFailed
        }

        let sampleSide = 540
        let aspect = CGFloat(sourceCG.width) / CGFloat(max(sourceCG.height, 1))
        let sampleWidth = aspect >= 1 ? sampleSide : max(1, Int((CGFloat(sampleSide) * aspect).rounded()))
        let sampleHeight = aspect >= 1 ? max(1, Int((CGFloat(sampleSide) / aspect).rounded())) : sampleSide
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        var pixels = [UInt8](repeating: 255, count: sampleWidth * sampleHeight * 4)
        let didSample = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let bitmap = CGContext(data: buffer.baseAddress, width: sampleWidth, height: sampleHeight,
                                         bitsPerComponent: 8, bytesPerRow: sampleWidth * 4,
                                         space: colorSpace, bitmapInfo: bitmapInfo) else { return false }
            bitmap.interpolationQuality = .high
            bitmap.draw(sourceCG, in: CGRect(x: 0, y: 0, width: sampleWidth, height: sampleHeight))
            return true
        }
        guard didSample else { throw SketchifyError.processingFailed }

        func rgb(_ x: Int, _ y: Int) -> (CGFloat, CGFloat, CGFloat) {
            let px = min(sampleWidth - 1, max(0, x))
            let py = min(sampleHeight - 1, max(0, y))
            let offset = (py * sampleWidth + px) * 4
            return (CGFloat(pixels[offset]) / 255, CGFloat(pixels[offset + 1]) / 255,
                    CGFloat(pixels[offset + 2]) / 255)
        }
        func luminance(_ x: Int, _ y: Int) -> CGFloat {
            let color = rgb(x, y)
            return color.0 * 0.2126 + color.1 * 0.7152 + color.2 * 0.0722
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: outputWidth, height: outputHeight)
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let artwork = renderer.image { imageContext in
            let cg = imageContext.cgContext
            cg.setFillColor(colored ? UIColor(red: 0.99, green: 0.982, blue: 0.952, alpha: 1).cgColor : UIColor.white.cgColor)
            cg.fill(CGRect(origin: .zero, size: size))

            let scaleX = size.width / CGFloat(sampleWidth)
            let scaleY = size.height / CGFloat(sampleHeight)
            let step = 2
            let defaultAngle: CGFloat = -.pi / 5

            for y in stride(from: step, to: sampleHeight - step, by: step) {
                for x in stride(from: step, to: sampleWidth - step, by: step) {
                    let lum = luminance(x, y)
                    let darkness = 1 - lum
                    let seed = (x * 73 + y * 151) % 101
                    if lum > 0.965, seed % 3 != 0 { continue }

                    let gx = luminance(x + 1, y) - luminance(x - 1, y)
                    let gy = luminance(x, y + 1) - luminance(x, y - 1)
                    let angle = hypot(gx, gy) > 0.025 ? atan2(gy, gx) + .pi / 2 : defaultAngle
                    let length = CGFloat(step) * (1.1 + darkness * 1.15)
                    let center = CGPoint(x: (CGFloat(x) + 0.5) * scaleX,
                                         y: (CGFloat(y) + 0.5) * scaleY)
                    let dx = cos(angle) * length * scaleX / 2
                    let dy = sin(angle) * length * scaleY / 2
                    let variation = CGFloat(seed % 13) / 100
                    let alpha = min(0.64, (colored ? 0.24 : 0.12) + darkness * (colored ? 0.40 : 0.34))
                    let color: UIColor
                    if colored {
                        let sampled = rgb(x, y)
                        color = UIColor(red: min(1, max(0, sampled.0 * (0.94 + variation))),
                                        green: min(1, max(0, sampled.1 * (0.94 + variation))),
                                        blue: min(1, max(0, sampled.2 * (0.94 + variation))), alpha: alpha)
                    } else {
                        let lead = max(0.04, min(0.48, 0.47 - darkness * 0.34))
                        color = UIColor(white: lead, alpha: alpha + 0.12)
                    }

                    cg.setStrokeColor(color.cgColor)
                    cg.setLineCap(.round)
                    cg.setLineWidth(max(0.65, (0.9 + darkness * 1.15) * min(scaleX, scaleY) / 2.15))
                    let path = CGMutablePath()
                    path.move(to: CGPoint(x: center.x - dx, y: center.y - dy))
                    let wobble = CGFloat((seed % 9) - 4) * min(scaleX, scaleY) * 0.025
                    path.addQuadCurve(to: CGPoint(x: center.x + dx, y: center.y + dy),
                                      control: CGPoint(x: center.x + sin(angle) * wobble,
                                                       y: center.y - cos(angle) * wobble))
                    cg.addPath(path)
                    cg.strokePath()

                    // Darker passages receive a second, offset layer like repeated pencil passes.
                    if (colored && (darkness > 0.08 || seed % 3 == 0)) || (darkness > 0.42 && seed % 4 == 0) {
                        cg.setAlpha(colored ? 0.56 : 0.42)
                        cg.setLineWidth(max(0.55, min(scaleX, scaleY) * (colored ? 0.58 : 0.42)))
                        let offset = min(scaleX, scaleY) * (0.25 + CGFloat(seed % 5) * 0.12)
                        cg.move(to: CGPoint(x: center.x - dx - sin(angle) * offset,
                                            y: center.y - dy + cos(angle) * offset))
                        cg.addLine(to: CGPoint(x: center.x + dx - sin(angle) * offset,
                                               y: center.y + dy + cos(angle) * offset))
                        cg.strokePath()
                        cg.setAlpha(1)
                    }
                }
            }
        }

        guard let outputCG = artwork.cgImage else { throw SketchifyError.processingFailed }
        let image = CIImage(cgImage: outputCG)
        // A very light underdrawing keeps broad forms connected beneath the visible
        // pencil marks. The stroke layer remains dominant, especially in monochrome.
        let underdrawing = CIFilter.colorControls()
        underdrawing.inputImage = source
        underdrawing.saturation = colored ? 0.78 : 0
        underdrawing.contrast = colored ? 0.68 : 0.32
        underdrawing.brightness = colored ? 0.16 : 0.48
        guard let tonedUnderdrawing = underdrawing.outputImage?.cropped(to: image.extent) else {
            throw SketchifyError.processingFailed
        }
        let pencilBlend = CIFilter.softLightBlendMode()
        pencilBlend.inputImage = tonedUnderdrawing
        pencilBlend.backgroundImage = image
        let layeredPencil = (pencilBlend.outputImage ?? image).cropped(to: image.extent)
        let paper = try SketchImageUtilities.paperGrain(
            extent: image.extent, variation: colored ? 0.055 : 0.075, base: 0.965
        )
        return try SketchImageUtilities.multiply(foreground: paper, background: layeredPencil, extent: image.extent)
    }
}
