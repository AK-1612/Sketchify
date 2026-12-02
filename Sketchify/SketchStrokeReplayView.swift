import CoreGraphics
import SwiftUI
import UIKit

/// Reveals the selected sketch mode through tone-guided pencil paths.
struct SketchStrokeReplayView: View {
    let image: UIImage
    let style: SketchStyle
    let onCompletion: () -> Void
    @State private var marks: [SketchMark] = []
    @State private var startedAt: Date?

    var body: some View {
        GeometryReader { geometry in
            let width = CGFloat(marks.first?.canvasWidth ?? 1)
            let height = CGFloat(marks.first?.canvasHeight ?? 1)
            let imageRect = fittedRect(imageWidth: width, imageHeight: height, in: geometry.size)
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: startedAt == nil)) { timeline in
                let progress = startedAt.map { min(1, max(0, timeline.date.timeIntervalSince($0) / 6.0)) } ?? 0
                let visibleCount = min(marks.count, Int(CGFloat(marks.count) * progress))
                ZStack {
                    Color(uiColor: .secondarySystemGroupedBackground)
                    Image(uiImage: image).resizable().scaledToFit().mask { strokeMask(progress: progress) }
                    if visibleCount > 0, visibleCount < marks.count {
                        let mark = marks[visibleCount - 1]
                        Image(systemName: "pencil.tip")
                            .font(.system(size: 24, weight: .semibold)).foregroundStyle(Color.primary)
                            .rotationEffect(.radians(atan2(-(mark.end.y - mark.start.y), mark.end.x - mark.start.x)))
                            .position(map(mark.end, in: imageRect))
                    }
                }.frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .accessibilityLabel("Selected sketch style being drawn")
        .task { await playReplay() }
    }

    private func strokeMask(progress: CGFloat) -> some View {
        let count = min(marks.count, Int(CGFloat(marks.count) * progress))
        return Canvas { context, size in
            let width = CGFloat(marks.first?.canvasWidth ?? 1)
            let height = CGFloat(marks.first?.canvasHeight ?? 1)
            let scale = min(size.width / width, size.height / height)
            let rect = fittedRect(imageWidth: width, imageHeight: height, in: size)
            for mark in marks.prefix(count) {
                var path = Path()
                path.move(to: map(mark.start, in: rect))
                path.addQuadCurve(to: map(mark.end, in: rect), control: map(mark.control, in: rect))
                context.stroke(path, with: .color(.white), style: StrokeStyle(
                    lineWidth: max(2, (mark.width + 0.7) * scale * 1.5), lineCap: .round))
            }
        }
    }

    private func map(_ point: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + point.x * rect.width, y: rect.minY + (1 - point.y) * rect.height)
    }

    private func fittedRect(imageWidth: CGFloat, imageHeight: CGFloat, in size: CGSize) -> CGRect {
        let scale = min(size.width / imageWidth, size.height / imageHeight)
        return CGRect(x: (size.width - imageWidth * scale) / 2, y: (size.height - imageHeight * scale) / 2,
                      width: imageWidth * scale, height: imageHeight * scale)
    }

    @MainActor private func playReplay() async {
        marks = SketchStrokePlanner.makeMarks(from: image, style: style)
        guard !marks.isEmpty else { onCompletion(); return }
        startedAt = Date()
        do { try await Task.sleep(nanoseconds: 6_000_000_000) } catch { return }
        guard !Task.isCancelled else { return }
        onCompletion()
    }
}

private struct SketchMark {
    let start: CGPoint
    let control: CGPoint
    let end: CGPoint
    let width: CGFloat
    let opacity: Double
    let canvasWidth: Int
    let canvasHeight: Int
}

private enum SketchStrokePlanner {
    static func makeMarks(from image: UIImage, style: SketchStyle) -> [SketchMark] {
        guard let source = image.cgImage else { return [] }

        let longestSide = 260
        let aspect = CGFloat(source.width) / CGFloat(max(1, source.height))
        let width = aspect >= 1 ? longestSide : max(1, Int((CGFloat(longestSide) * aspect).rounded()))
        let height = aspect >= 1 ? max(1, Int((CGFloat(longestSide) / aspect).rounded())) : longestSide
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        var pixels = [UInt8](repeating: 255, count: width * height * 4)

        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else { return false }
            context.interpolationQuality = .high
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return [] }

        func luminance(_ x: Int, _ y: Int) -> CGFloat {
            let px = min(width - 1, max(0, x))
            let py = min(height - 1, max(0, y))
            let offset = (py * width + px) * 4
            let red = CGFloat(pixels[offset]) / 255
            let green = CGFloat(pixels[offset + 1]) / 255
            let blue = CGFloat(pixels[offset + 2]) / 255
            return red * 0.2126 + green * 0.7152 + blue * 0.0722
        }

        let step = 3
        let defaultAngle: CGFloat = style == .coloredPencil ? -.pi / 5 : -.pi / 4
        var marks: [SketchMark] = []

        for y in stride(from: step, to: height - step, by: step) {
            let columns = stride(from: step, to: width - step, by: step)
            let orderedColumns = y / step % 2 == 0 ? Array(columns) : Array(columns.reversed())
            for x in orderedColumns {
                let darkness = 1 - luminance(x, y)
                let gradientX = luminance(x + 1, y) - luminance(x - 1, y)
                let gradientY = luminance(x, y + 1) - luminance(x, y - 1)
                let gradientStrength = hypot(gradientX, gradientY)
                let angle = gradientStrength > 0.035
                    ? atan2(gradientY, gradientX) + .pi / 2
                    : defaultAngle
                let seed = CGFloat((x * 73 + y * 151) % 101) / 100
                let center = CGPoint(x: CGFloat(x) / CGFloat(width), y: CGFloat(y) / CGFloat(height))

                appendMark(
                    center: center,
                    angle: angle,
                    length: CGFloat(step) * (0.75 + darkness * 0.9),
                    width: 0.35 + darkness * (style == .charcoal ? 1.05 : 0.7),
                    opacity: min(0.62, 0.08 + Double(darkness) * (style == .charcoal ? 0.58 : 0.44)),
                    bend: (seed - 0.5) * CGFloat(step) * 0.65,
                    canvasWidth: width,
                    canvasHeight: height,
                    into: &marks
                )

                if style == .charcoal, darkness > 0.58, (x + y) % 3 == 0 {
                    appendMark(
                        center: center,
                        angle: angle + .pi / 3,
                        length: CGFloat(step) * (0.6 + darkness * 0.6),
                        width: 0.45 + darkness * 0.75,
                        opacity: min(0.46, Double(darkness) * 0.4),
                        bend: -(seed - 0.5) * CGFloat(step) * 0.5,
                        canvasWidth: width,
                        canvasHeight: height,
                        into: &marks
                    )
                }
            }
        }
        return marks
    }

    private static func appendMark(
        center: CGPoint,
        angle: CGFloat,
        length: CGFloat,
        width: CGFloat,
        opacity: Double,
        bend: CGFloat,
        canvasWidth: Int,
        canvasHeight: Int,
        into marks: inout [SketchMark]
    ) {
        let direction = CGPoint(x: cos(angle), y: sin(angle))
        let normal = CGPoint(x: -direction.y, y: direction.x)
        let start = CGPoint(
            x: center.x - direction.x * length / CGFloat(canvasWidth) / 2,
            y: center.y - direction.y * length / CGFloat(canvasHeight) / 2
        )
        let end = CGPoint(
            x: center.x + direction.x * length / CGFloat(canvasWidth) / 2,
            y: center.y + direction.y * length / CGFloat(canvasHeight) / 2
        )
        let control = CGPoint(
            x: center.x + normal.x * bend / CGFloat(canvasWidth),
            y: center.y + normal.y * bend / CGFloat(canvasHeight)
        )
        marks.append(SketchMark(
            start: start,
            control: control,
            end: end,
            width: width,
            opacity: opacity,
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight
        ))
    }
}
