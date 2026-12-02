import CoreImage
import CoreImage.CIFilterBuiltins

/// Graphite: soft tonal shading, fine contour marks and restrained single-direction hatching.
enum GraphiteRenderer {
    static func render(source: CIImage, extent: CGRect) throws -> CIImage {
        let gray = try SketchImageUtilities.grayscale(source, contrast: 0.94)
        let dodge = try SketchImageUtilities.dodgeSketch(
            grayscale: gray,
            extent: extent,
            blurRadius: max(12, extent.width / 85)
        )

        // Preserve midtones instead of letting color-dodge push most pixels to white.
        let softened = try SketchImageUtilities.tone(
            dodge, contrast: 0.76, brightness: 0.075, extent: extent
        )
        let tonal = try SketchImageUtilities.gamma(softened, power: 0.88, extent: extent)

        let edges = try SketchImageUtilities.darkContours(from: gray, intensity: 0.38, extent: extent)
        let subtleEdges = try SketchImageUtilities.tone(
            edges, contrast: 0.58, brightness: 0.34, extent: extent
        )
        let outlined = try SketchImageUtilities.multiply(
            foreground: subtleEdges, background: tonal, extent: extent
        )

        let shadowMask = try SketchImageUtilities.invert(tonal, extent: extent)
        let hatch = try SketchImageUtilities.hatchTexture(
            extent: extent,
            spacing: max(10, extent.width / 78),
            lineWidth: max(0.55, extent.width / 2200),
            angle: -32,
            lineGray: 242
        )
        let maskedHatch = try SketchImageUtilities.blendWithMask(
            foreground: hatch,
            background: CIImage(color: .white).cropped(to: extent),
            mask: shadowMask,
            extent: extent
        )
        let hatched = try SketchImageUtilities.multiply(
            foreground: maskedHatch, background: outlined, extent: extent
        )

        let grain = try SketchImageUtilities.paperGrain(
            extent: extent, variation: 0.035, base: 0.965
        )
        let textured = try SketchImageUtilities.multiply(
            foreground: grain, background: hatched, extent: extent
        )

        let sharpen = CIFilter.sharpenLuminance()
        sharpen.inputImage = textured
        sharpen.sharpness = 0.18
        return (sharpen.outputImage ?? textured).cropped(to: extent)
    }
}
