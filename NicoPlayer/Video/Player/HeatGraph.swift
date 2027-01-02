import SwiftUI

/// シークバーの上に重ねる、コメントの多い場面の山。見るだけで、操作はシークバーが受け取る。
struct HeatGraph: View {
    /// 動画を等しい長さに区切った、区間ごとの多さ(0〜1)。
    let levels: [Double]

    var body: some View {
        HeatShape(levels: levels)
            .fill(.white.opacity(0.45))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct HeatShape: Shape {
    let levels: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard levels.count > 1 else { return path }
        let step = rect.width / CGFloat(levels.count)
        let points = levels.enumerated().map { index, level in
            CGPoint(x: rect.minX + step * (CGFloat(index) + 0.5), y: rect.maxY - rect.height * CGFloat(level))
        }
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: points[0].y))
        // 隣り合う点の真ん中を通る曲線でつなぐ。
        for (point, next) in zip(points, points.dropFirst()) {
            path.addQuadCurve(to: CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2), control: point)
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: points[points.count - 1].y))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
