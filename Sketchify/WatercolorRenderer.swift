import CoreImage
import CoreImage.CIFilterBuiltins

/// Builds transparent-looking pigment washes, soft value boundaries, and restrained
/// pigment edges. All filtering stays in Core Image until the final image is rendered.
enum WatercolorRenderer {
    static func render(source: CIImage, extent: CGRect, colored: Bool = false) throws -> CIImage {
        let softenedFilter = CIFilter.gaussianBlur()
        softenedFilter.inputImage = source.clampedToExtent()
        softenedFilter.radius = Float(max(2.2, extent.width / 360))
        guard let softened = softenedFilter.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }

        let posterize = CIFilter(name: "CIColorPosterize")
        posterize?.setValue(softened, forKey: kCIInputImageKey)
        posterize?.setValue(colored ? 7 : 6, forKey: "inputLevels")
        guard let pigment = posterize?.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }

        let washControls = CIFilter.colorControls()
        washControls.inputImage = pigment
        washControls.saturation = colored ? 0.92 : 0
        washControls.contrast = colored ? 0.92 : 0.88
        washControls.brightness = colored ? 0.035 : 0.045
        guard let wash = washControls.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }

        // Preserve a little more definition around object boundaries, but soften the
        // contour itself so it feels like pigment collecting at a wet edge.
        let edgeSource = try SketchImageUtilities.grayscale(softened, contrast: 1.08)
        let contours = try SketchImageUtilities.darkContours(
            from: edgeSource, intensity: colored ? 0.72 : 0.62, extent: extent
        )
        let edgeBlur = CIFilter.gaussianBlur()
        edgeBlur.inputImage = contours
        edgeBlur.radius = Float(max(0.75, extent.width / 1700))
        guard let softContours = edgeBlur.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        let edgeWeight = CIFilter.colorControls()
        edgeWeight.inputImage = softContours
        edgeWeight.saturation = 0
        edgeWeight.contrast = colored ? 0.52 : 0.68
        edgeWeight.brightness = colored ? 0.12 : 0.08
        guard let edgePigment = edgeWeight.outputImage?.cropped(to: extent) else {
            throw SketchifyError.processingFailed
        }
        var painted = try SketchImageUtilities.multiply(
            foreground: edgePigment, background: wash, extent: extent
        )

        // Two broad, faint pigment blooms create uneven wash coverage without
        // introducing a costly per-pixel CPU pass.
        let bloom = CIFilter.gaussianBlur()
        bloom.inputImage = wash.clampedToExtent()
        bloom.radius = Float(max(5, extent.width / 210))
        if let bloomImage = bloom.outputImage?.cropped(to: extent) {
            let bloomTone = CIFilter.colorControls()
            bloomTone.inputImage = bloomImage
            bloomTone.saturation = colored ? 0.76 : 0
            bloomTone.contrast = 0.82
            bloomTone.brightness = 0.025
            if let tonedBloom = bloomTone.outputImage?.cropped(to: extent) {
                let blend = CIFilter.softLightBlendMode()
                blend.inputImage = tonedBloom
                blend.backgroundImage = painted
                painted = (blend.outputImage ?? painted).cropped(to: extent)
            }
        }

        let paper = try SketchImageUtilities.paperGrain(
            extent: extent, variation: colored ? 0.038 : 0.045, base: 0.98
        )
        return try SketchImageUtilities.multiply(foreground: paper, background: painted, extent: extent)
    }
}
