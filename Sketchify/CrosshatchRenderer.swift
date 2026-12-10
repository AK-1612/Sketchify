import CoreImage
import CoreImage.CIFilterBuiltins

/// A line-first engraving renderer with separate shadow, midtone, and deep-shadow
/// hatch passes. Charcoal keeps its soft tonal shading; this renderer emphasizes ink.
enum CrosshatchRenderer {
    static func render(source: CIImage, extent: CGRect) throws -> CIImage {
        let gray = try SketchImageUtilities.grayscale(source, contrast: 1.12)
        let shading = try SketchImageUtilities.dodgeSketch(
            grayscale: gray, extent: extent, blurRadius: max(6, extent.width / 190)
        )
        let tonalBase = try SketchImageUtilities.tone(
            shading, contrast: 1.13, brightness: -0.035, extent: extent
        )
        let shadowMask = try SketchImageUtilities.invert(tonalBase, extent: extent)

        let firstPass = try hatch(extent: extent, spacingScale: 116, widthScale: 1360,
                                  angle: -38, secondAngle: nil, gray: 190)
        let midtoneMask = try SketchImageUtilities.tone(
            shadowMask, contrast: 0.82, brightness: -0.16, extent: extent
        )
        let midtonePass = try hatch(extent: extent, spacingScale: 82, widthScale: 1120,
                                    angle: 43, secondAngle: nil, gray: 198)
        let deepShadowPass = try hatch(extent: extent, spacingScale: 58, widthScale: 920,
                                       angle: 4, secondAngle: nil, gray: 182)

        let white = CIImage(color: .white).cropped(to: extent)
        let baseHatch = try SketchImageUtilities.blendWithMask(
            foreground: firstPass, background: white, mask: shadowMask, extent: extent
        )
        let midtones = try SketchImageUtilities.blendWithMask(
            foreground: midtonePass, background: baseHatch, mask: midtoneMask, extent: extent
        )
        let deepMask = try SketchImageUtilities.tone(
            shadowMask, contrast: 1.6, brightness: -0.35, extent: extent
        )
        let engraved = try SketchImageUtilities.blendWithMask(
            foreground: deepShadowPass, background: midtones, mask: deepMask, extent: extent
        )

        let edges = try SketchImageUtilities.darkContours(from: gray, intensity: 0.96, extent: extent)
        let crispEdges = try SketchImageUtilities.tone(
            edges, contrast: 0.95, brightness: 0.015, extent: extent
        )
        let outlined = try SketchImageUtilities.multiply(
            foreground: crispEdges, background: engraved, extent: extent
        )
        let paper = try SketchImageUtilities.paperGrain(
            extent: extent, variation: 0.052, base: 0.97
        )
        return try SketchImageUtilities.multiply(foreground: paper, background: outlined, extent: extent)
    }

    private static func hatch(
        extent: CGRect, spacingScale: CGFloat, widthScale: CGFloat,
        angle: CGFloat, secondAngle: CGFloat?, gray: UInt8
    ) throws -> CIImage {
        try SketchImageUtilities.hatchTexture(
            extent: extent,
            spacing: max(5, extent.width / spacingScale),
            lineWidth: max(0.65, extent.width / widthScale),
            angle: angle,
            secondAngle: secondAngle,
            lineGray: gray
        )
    }
}
