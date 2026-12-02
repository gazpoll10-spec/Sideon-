import CoreGraphics

/// Maps between a view and an image for aspect-fit and aspect-fill.
/// Camera preview uses fill. The imported-frame viewer uses fit.
enum ImageGeometry {
    static func viewPointToImage(
        _ viewPoint: CGPoint,
        viewSize: CGSize,
        imageSize: CGSize,
        fill: Bool
    ) -> CGPoint? {
        guard viewSize.width > 1, viewSize.height > 1, imageSize.width > 1, imageSize.height > 1 else {
            return nil
        }
        let scale = fill
            ? max(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
            : min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let displayed = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        let origin = CGPoint(
            x: (viewSize.width - displayed.width) / 2,
            y: (viewSize.height - displayed.height) / 2
        )
        let x = (viewPoint.x - origin.x) / scale
        let y = (viewPoint.y - origin.y) / scale
        guard x >= -4, y >= -4, x <= imageSize.width + 4, y <= imageSize.height + 4 else { return nil }
        return CGPoint(
            x: min(max(x, 0), imageSize.width - 1),
            y: min(max(y, 0), imageSize.height - 1)
        )
    }

    static func imagePointToView(
        _ imagePoint: CGPoint,
        viewSize: CGSize,
        imageSize: CGSize,
        fill: Bool
    ) -> CGPoint? {
        guard viewSize.width > 1, viewSize.height > 1, imageSize.width > 1, imageSize.height > 1 else {
            return nil
        }
        let scale = fill
            ? max(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
            : min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let displayed = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        let origin = CGPoint(
            x: (viewSize.width - displayed.width) / 2,
            y: (viewSize.height - displayed.height) / 2
        )
        return CGPoint(x: origin.x + imagePoint.x * scale, y: origin.y + imagePoint.y * scale)
    }

    /// The preview shows the full camera buffer. Detection runs on a smaller gray image.
    static func viewPointToAnalysis(
        _ viewPoint: CGPoint,
        viewSize: CGSize,
        bufferSize: CGSize,
        analysisSize: CGSize
    ) -> CGPoint? {
        guard let bufferPoint = viewPointToImage(viewPoint, viewSize: viewSize, imageSize: bufferSize, fill: true) else {
            return nil
        }
        guard bufferSize.width > 1, bufferSize.height > 1, analysisSize.width > 1, analysisSize.height > 1 else {
            return nil
        }
        return CGPoint(
            x: bufferPoint.x * analysisSize.width / bufferSize.width,
            y: bufferPoint.y * analysisSize.height / bufferSize.height
        )
    }

    static func analysisPointToView(
        _ analysisPoint: CGPoint,
        viewSize: CGSize,
        bufferSize: CGSize,
        analysisSize: CGSize
    ) -> CGPoint? {
        guard analysisSize.width > 1, analysisSize.height > 1 else { return nil }
        let bufferPoint = CGPoint(
            x: analysisPoint.x * bufferSize.width / analysisSize.width,
            y: analysisPoint.y * bufferSize.height / analysisSize.height
        )
        return imagePointToView(bufferPoint, viewSize: viewSize, imageSize: bufferSize, fill: true)
    }
}
