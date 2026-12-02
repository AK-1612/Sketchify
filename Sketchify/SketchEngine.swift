import CoreImage
import UIKit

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
        switch style {
        case .graphite:
            rendered = try GraphiteRenderer.render(source: source, extent: extent)
        case .charcoal:
            rendered = try CharcoalRenderer.render(source: source, extent: extent)
        }

        let output = rendered.cropped(to: extent)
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
