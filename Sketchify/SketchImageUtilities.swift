import CoreImage
import CoreImage.CIFilterBuiltins
import CoreGraphics
import Foundation
import UIKit

/// Shared Core Image operations used by the independent sketch renderers.
enum SketchImageUtilities {
    /// Adds a small artist's monogram and hand-drawn flourish to the lower-right corner.
    /// The full name is used only to derive the initials, so the mark reads as a signature
    /// rather than a second title printed over the artwork.
    static func signedArtwork(_ image: UIImage, artist: String, style: SketchStyle) -> UIImage {
        let trimmed = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return image }

        let initials = trimmed
            .split(whereSeparator: { $0.isWhitespace || $0 == "-" })
            .prefix(2)
            .compactMap(\.first)
            .map(String.init)
            .joined()
            .uppercased()
        guard !initials.isEmpty else { return image }

        let size = image.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            image.draw(in: CGRect(origin: .zero, size: size))

            let context = renderer.cgContext
            let ink: UIColor
            switch style {
            case .charcoal: ink = UIColor(red: 0.20, green: 0.17, blue: 0.14, alpha: 0.84)
            case .coloredPencil: ink = UIColor(red: 0.40, green: 0.20, blue: 0.13, alpha: 0.86)
            case .watercolor: ink = UIColor(red: 0.19, green: 0.25, blue: 0.38, alpha: 0.78)
            case .crosshatch: ink = UIColor(red: 0.13, green: 0.14, blue: 0.16, alpha: 0.88)
            }
            let fontSize = max(20, size.width * 0.052)
            let font = UIFont(name: "SnellRoundhand-Bold", size: fontSize)
                ?? UIFont.italicSystemFont(ofSize: fontSize)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: ink,
                .strokeColor: UIColor.white.withAlphaComponent(0.48),
                .strokeWidth: -0.7
            ]
            let text = NSAttributedString(string: initials, attributes: attributes)
            let textSize = text.size()
            let marginX = size.width * 0.055
            let marginY = size.height * 0.045
            let origin = CGPoint(x: size.width - marginX - textSize.width,
                                 y: size.height - marginY - textSize.height)

            context.saveGState()
            context.translateBy(x: origin.x + textSize.width / 2, y: origin.y + textSize.height / 2)
            context.rotate(by: -.pi / 24)
            text.draw(at: CGPoint(x: -textSize.width / 2, y: -textSize.height / 2))

            // A tapered, slightly rising pen stroke makes the initials read as a signed mark.
            let flourish = UIBezierPath()
            flourish.move(to: CGPoint(x: -textSize.width * 0.38, y: textSize.height * 0.31))
            flourish.addCurve(to: CGPoint(x: textSize.width * 0.76, y: textSize.height * 0.20),
                              controlPoint1: CGPoint(x: textSize.width * 0.12, y: textSize.height * 0.58),
                              controlPoint2: CGPoint(x: textSize.width * 0.44, y: textSize.height * 0.05))
            ink.setStroke()
            flourish.lineWidth = max(1.1, size.width * 0.0015)
            flourish.lineCapStyle = .round
            flourish.stroke()
            context.restoreGState()
        }
    }

    static func grayscale(_ image: CIImage, contrast: Float = 1) throws -> CIImage {
        let filter = CIFilter.colorControls()
        filter.inputImage = image
        filter.saturation = 0
        filter.contrast = contrast
        filter.brightness = 0
        guard let output = filter.outputImage else { throw SketchifyError.processingFailed }
        return output
    }

    /// Pencil-style continuous shading from inverted blur and color-dodge blending.
    static func dodgeSketch(grayscale: CIImage, extent: CGRect, blurRadius: CGFloat) throws -> CIImage {
        let invertFilter = CIFilter.colorInvert()
        invertFilter.inputImage = grayscale
        guard let inverted = invertFilter.outputImage else { throw SketchifyError.processingFailed }

        let blurFilter = CIFilter.gaussianBlur()
        blurFilter.inputImage = inverted
        blurFilter.radius = Float(blurRadius)
        guard let blurred = blurFilter.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }

        let dodgeFilter = CIFilter.colorDodgeBlendMode()
        dodgeFilter.inputImage = blurred
        dodgeFilter.backgroundImage = grayscale
        guard let output = dodgeFilter.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        return output
    }

    /// Produces dark edge marks on a white field.
    static func darkContours(from image: CIImage, intensity: Float, extent: CGRect) throws -> CIImage {
        guard let edgeFilter = CIFilter(name: "CIEdges") else { throw SketchifyError.processingFailed }
        edgeFilter.setValue(image, forKey: kCIInputImageKey)
        edgeFilter.setValue(intensity, forKey: "inputIntensity")
        guard let edges = edgeFilter.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        let invertFilter = CIFilter.colorInvert()
        invertFilter.inputImage = edges
        guard let output = invertFilter.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        return output
    }

    static func multiply(foreground: CIImage, background: CIImage, extent: CGRect) throws -> CIImage {
        let filter = CIFilter.multiplyBlendMode()
        filter.inputImage = foreground
        filter.backgroundImage = background
        guard let output = filter.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        return output
    }

    static func blendWithMask(foreground: CIImage, background: CIImage, mask: CIImage, extent: CGRect) throws -> CIImage {
        let filter = CIFilter.blendWithMask()
        filter.inputImage = foreground
        filter.backgroundImage = background
        filter.maskImage = mask
        guard let output = filter.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        return output
    }

    static func invert(_ image: CIImage, extent: CGRect) throws -> CIImage {
        let filter = CIFilter.colorInvert()
        filter.inputImage = image
        guard let output = filter.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        return output
    }

    static func tone(_ image: CIImage, contrast: Float, brightness: Float, extent: CGRect) throws -> CIImage {
        let filter = CIFilter.colorControls()
        filter.inputImage = image
        filter.saturation = 0
        filter.contrast = contrast
        filter.brightness = brightness
        guard let output = filter.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        return output
    }

    static func gamma(_ image: CIImage, power: Float, extent: CGRect) throws -> CIImage {
        let filter = CIFilter.gammaAdjust()
        filter.inputImage = image
        filter.power = power
        guard let output = filter.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        return output
    }

    /// Creates clean, repeatable parallel hatch marks with Core Graphics rather than
    /// evaluating trigonometric functions for every pixel.
    static func hatchTexture(
        extent: CGRect,
        spacing: CGFloat,
        lineWidth: CGFloat,
        angle: CGFloat,
        secondAngle: CGFloat? = nil,
        lineGray: UInt8 = 220
    ) throws -> CIImage {
        let width = max(1, Int(extent.width.rounded(.up)))
        let height = max(1, Int(extent.height.rounded(.up)))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { throw SketchifyError.processingFailed }

        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setStrokeColor(CGColor(gray: CGFloat(lineGray) / 255, alpha: 1))
        context.setLineWidth(max(0.5, lineWidth))
        context.setLineCap(.round)

        let diagonal = hypot(CGFloat(width), CGFloat(height))
        let step = max(3, spacing)

        func drawLines(at degrees: CGFloat) {
            context.saveGState()
            context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
            context.rotate(by: degrees * .pi / 180)
            var offset = -diagonal
            var lane = 0
            while offset <= diagonal {
                let laneSeed = CGFloat((lane * 37 + 19) % 101) / 100
                let gray = min(0.98, max(0.68, CGFloat(lineGray) / 255 + (laneSeed - 0.5) * 0.16))
                context.setStrokeColor(CGColor(gray: gray, alpha: 1))
                context.setLineWidth(max(0.5, lineWidth * (0.72 + laneSeed * 0.6)))
                let path = CGMutablePath()
                var along = -diagonal
                let interval: CGFloat = max(12, diagonal / 90)
                let phase = laneSeed * .pi * 2
                path.move(to: CGPoint(x: offset + sin(phase) * lineWidth, y: along))
                while along < diagonal {
                    let next = min(diagonal, along + interval)
                    let wave = sin(next * 0.013 + phase) * lineWidth * 1.6
                    let wobble = cos(next * 0.021 + phase * 1.7) * lineWidth * 0.9
                    path.addQuadCurve(
                        to: CGPoint(x: offset + wave, y: next),
                        control: CGPoint(x: offset + wobble, y: (along + next) / 2)
                    )
                    along = next
                }
                context.addPath(path)
                context.strokePath()
                offset += step
                lane += 1
            }
            context.restoreGState()
        }

        drawLines(at: angle)
        if let secondAngle { drawLines(at: secondAngle) }

        guard let cgImage = context.makeImage() else { throw SketchifyError.processingFailed }
        return CIImage(cgImage: cgImage)
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
            .cropped(to: extent)
    }

    /// Generates subtle monochrome grain. Keep variation low for fine-detail photographs.
    static func paperGrain(extent: CGRect, variation: CGFloat, base: CGFloat) throws -> CIImage {
        let randomFilter = CIFilter.randomGenerator()
        guard let randomImage = randomFilter.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        let grayFilter = CIFilter.colorControls()
        grayFilter.inputImage = randomImage
        grayFilter.saturation = 0
        grayFilter.contrast = 1
        grayFilter.brightness = 0
        guard let grayNoise = grayFilter.outputImage else { throw SketchifyError.processingFailed }

        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = grayNoise
        matrix.rVector = CIVector(x: variation, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: variation, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: variation, w: 0)
        matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        matrix.biasVector = CIVector(x: base, y: base, z: base, w: 0)
        guard let output = matrix.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        return output
    }
}
