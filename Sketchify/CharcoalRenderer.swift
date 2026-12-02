import CoreImage
import CoreImage.CIFilterBuiltins

/// Charcoal: stronger tonal masses, softened edges, cross-hatching and coarser grain.
enum CharcoalRenderer {
    static func render(source: CIImage, extent: CGRect, crosshatch: Bool = true) throws -> CIImage {
        let gray = try SketchImageUtilities.grayscale(source, contrast: 1.0)
        let dodge = try SketchImageUtilities.dodgeSketch(
            grayscale: gray,
            extent: extent,
            blurRadius: max(7, extent.width / 150)
        )

        let dense = try SketchImageUtilities.tone(
            dodge, contrast: 1.04, brightness: -0.028, extent: extent
        )
        let compressed = try SketchImageUtilities.gamma(dense, power: 1.08, extent: extent)

        let edges = try SketchImageUtilities.darkContours(from: gray, intensity: 0.82, extent: extent)
        let edgeBlur = CIFilter.gaussianBlur()
        edgeBlur.inputImage = edges
        edgeBlur.radius = Float(max(0.6, extent.width / 2200))
        let softenedEdges = (edgeBlur.outputImage ?? edges).cropped(to: extent)
        let edgeTone = try SketchImageUtilities.tone(
            softenedEdges, contrast: 0.72, brightness: 0.18, extent: extent
        )
        let outlined = try SketchImageUtilities.multiply(
            foreground: edgeTone, background: compressed, extent: extent
        )

        let shadowMask = try SketchImageUtilities.invert(compressed, extent: extent)
        let hatch = try SketchImageUtilities.hatchTexture(
            extent: extent,
            spacing: max(crosshatch ? 6 : 9, extent.width / (crosshatch ? 142 : 105)),
            lineWidth: max(0.9, extent.width / (crosshatch ? 1320 : 1180)),
            angle: -35,
            secondAngle: crosshatch ? 42 : nil,
            lineGray: crosshatch ? 208 : 202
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
            extent: extent, variation: 0.105, base: 0.91
        )
        let textured = try SketchImageUtilities.multiply(
            foreground: grain, background: hatched, extent: extent
        )

        let soften = CIFilter.gaussianBlur()
        soften.inputImage = textured
        soften.radius = 0.35
        let softResult = (soften.outputImage ?? textured).cropped(to: extent)
        return try SketchImageUtilities.tone(
            softResult, contrast: 1.02, brightness: -0.008, extent: extent
        )
    }
}
