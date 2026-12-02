import CoreImage
import UIKit

/// Style-specific monochrome rendering pipelines built from on-device Core Image filters.
private enum SketchStyleRenderer {
    static func render(source: CIImage, extent: CGRect, style: SketchStyle) throws -> CIImage {
        switch style {
        case .charcoal:
            return try CharcoalRenderer.render(source: source, extent: extent, crosshatch: false)
        case .crosshatch:
            return try CharcoalRenderer.render(source: source, extent: extent)
        case .coloredPencil:
            return try ColoredPencilRenderer.render(source: source, extent: extent)
        case .watercolor:
            let gray = try SketchImageUtilities.grayscale(source, contrast: 0.82)
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = gray
            blur.radius = Float(max(2, extent.width / 280))
            let wash = (blur.outputImage ?? gray).cropped(to: extent)
            let edges = try SketchImageUtilities.darkContours(from: gray, intensity: 0.28, extent: extent)
            return try SketchImageUtilities.multiply(foreground: edges, background: wash, extent: extent)
        }
    }
}

/// Normalizes input orientation and dimensions, dispatches to the selected renderer,
/// then materializes the final Core Image output as a UIImage.
enum SketchEngine {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])
    private static let maximumDimension: CGFloat = 1800

    static func render(image: UIImage, style: SketchStyle) throws -> UIImage {
        let normalized = normalizedImage(image)
        guard let cgImage = normalized.cgImage else { throw SketchifyError.invalidImage }

        let source = CIImage(cgImage: cgImage)
        let extent = source.extent
        let rendered: CIImage
        rendered = try SketchStyleRenderer.render(source: source, extent: extent, style: style)

        let output = rendered.cropped(to: extent)
        guard let cgOutput = context.createCGImage(output, from: extent) else {
            throw SketchifyError.processingFailed
        }
        return UIImage(cgImage: cgOutput, scale: normalized.scale, orientation: .up)
    }

    /// Converts source color into a comic-like paint layer, then reinforces it with sketch tones.
    static func colorizedSketch(source image: UIImage, sketch: UIImage, style: SketchStyle) throws -> UIImage {
        let normalized = normalizedImage(image)
        guard let sourceCG = normalized.cgImage, let sketchCG = sketch.cgImage else {
            throw SketchifyError.invalidImage
        }
        if style == .coloredPencil {
            let colorSource = CIImage(cgImage: sourceCG)
            let colorResult = try ColoredPencilRenderer.render(
                source: colorSource, extent: colorSource.extent, colored: true
            )
            guard let colorCG = context.createCGImage(colorResult, from: colorResult.extent) else {
                throw SketchifyError.processingFailed
            }
            return UIImage(cgImage: colorCG, scale: normalized.scale, orientation: .up)
        }
        let source = CIImage(cgImage: sourceCG)
        let sketchImage = CIImage(cgImage: sketchCG)
        let extent = source.extent

        // Charcoal is a monochrome medium; show it on warm, textured paper instead of
        // applying the same false color treatment used by the color-capable styles.
        if style == .charcoal {
            let tint = CIFilter.colorMatrix()
            tint.inputImage = sketchImage
            tint.rVector = CIVector(x: 0.96, y: 0, z: 0, w: 0)
            tint.gVector = CIVector(x: 0, y: 0.92, z: 0, w: 0)
            tint.bVector = CIVector(x: 0, y: 0, z: 0.86, w: 0)
            tint.biasVector = CIVector(x: 0.025, y: 0.025, z: 0.035, w: 0)
            guard let toned = tint.outputImage?.cropped(to: extent) else {
                throw SketchifyError.processingFailed
            }
            let grain = try SketchImageUtilities.paperGrain(extent: extent, variation: 0.09, base: 0.98)
            let paper = try SketchImageUtilities.multiply(foreground: grain, background: toned, extent: extent)
            guard let charcoalCG = context.createCGImage(paper, from: extent) else {
                throw SketchifyError.processingFailed
            }
            return UIImage(cgImage: charcoalCG, scale: normalized.scale, orientation: .up)
        }

        let illustrated: CIImage
        if style == .watercolor {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = source.clampedToExtent()
            blur.radius = 4
            let softened = (blur.outputImage ?? source).cropped(to: extent)
            let posterize = CIFilter(name: "CIColorPosterize")
            posterize?.setValue(softened, forKey: kCIInputImageKey)
            posterize?.setValue(5, forKey: "inputLevels")
            illustrated = (posterize?.outputImage ?? softened).cropped(to: extent)
        } else if style == .crosshatch {
            let posterize = CIFilter(name: "CIColorPosterize")
            posterize?.setValue(source, forKey: kCIInputImageKey)
            posterize?.setValue(6, forKey: "inputLevels")
            let flatColor = posterize?.outputImage ?? source
            let comic = CIFilter(name: "CIComicEffect")
            comic?.setValue(flatColor, forKey: kCIInputImageKey)
            guard let output = comic?.outputImage?.cropped(to: extent) else {
                throw SketchifyError.processingFailed
            }
            illustrated = output
        } else {
            let comic = CIFilter(name: "CIComicEffect")
            comic?.setValue(source, forKey: kCIInputImageKey)
            guard let output = comic?.outputImage?.cropped(to: extent) else {
                throw SketchifyError.processingFailed
            }
            illustrated = output
        }
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = illustrated.clampedToExtent()
        blur.radius = style == .watercolor ? 2.5 : 0.35
        let softened = (blur.outputImage ?? illustrated).cropped(to: extent)

        let controls = CIFilter.colorControls()
        controls.inputImage = softened
        controls.saturation = style == .watercolor ? 0.72 : 1.02
        controls.contrast = style == .crosshatch ? 1.06 : 0.92
        controls.brightness = 0.06
        guard let colorBase = controls.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }

        let tone = CIFilter.colorControls()
        tone.inputImage = sketchImage
        tone.saturation = 0
        tone.contrast = style == .crosshatch ? 1.35 : 1.1
        tone.brightness = -0.035
        guard let strongSketch = tone.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        let multiply = CIFilter.multiplyBlendMode()
        multiply.inputImage = strongSketch
        multiply.backgroundImage = colorBase
        guard let output = multiply.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }

        guard let cgOutput = context.createCGImage(output, from: extent) else {
            throw SketchifyError.processingFailed
        }
        return UIImage(cgImage: cgOutput, scale: normalized.scale, orientation: .up)
    }

    private static func normalizedImage(_ image: UIImage) -> UIImage {
        let size = image.size
        let longestSide = max(size.width, size.height)
        let scaleFactor = min(1, maximumDimension / max(longestSide, 1))
        let targetSize = CGSize(
            width: max(1, (size.width * scaleFactor).rounded()),
            height: max(1, (size.height * scaleFactor).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
