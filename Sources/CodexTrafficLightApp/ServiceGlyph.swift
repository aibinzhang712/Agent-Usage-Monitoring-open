import SwiftUI

/// Provider identity is independent of the quota ring. Artwork is vector-based at every scale.
enum UsageService { case codex, muse, vpn }

struct ServiceGlyph: View {
    let service: UsageService
    var size: CGFloat = 14
    var compact = false
    var body: some View {
        Group {
            switch service {
            case .codex:
                if compact {
                    CodexMicroMark().stroke(.foreground, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                } else {
                    ProviderMark(service: .codex).fill(.foreground)
                }
            case .muse: ProviderMark(service: .muse).fill(.foreground)
            case .vpn:
                TrafficMicroMark().stroke(.foreground, style: StrokeStyle(lineWidth: compact ? 1.5 : 1.45, lineCap: .round, lineJoin: .round))
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// At 12 pt the complete knot has too many internal lines. The unboxed command mark
/// keeps the Codex command-line identity legible without a second enclosing contour.
private struct CodexMicroMark: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + w * 0.12, y: rect.minY + h * 0.25))
        p.addLine(to: CGPoint(x: rect.minX + w * 0.39, y: rect.minY + h * 0.50))
        p.addLine(to: CGPoint(x: rect.minX + w * 0.12, y: rect.minY + h * 0.75))
        p.move(to: CGPoint(x: rect.minX + w * 0.53, y: rect.minY + h * 0.75))
        p.addLine(to: CGPoint(x: rect.minX + w * 0.89, y: rect.minY + h * 0.75))
        return p
    }
}

/// Upload/download is the monitored quantity. Two clean strokes avoid a globe's
/// nested circles and grid, which compete with the surrounding allowance ring.
private struct TrafficMicroMark: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + w * x, y: rect.minY + h * y) }
        var p = Path()
        p.move(to: point(0.29, 0.82)); p.addLine(to: point(0.29, 0.18))
        p.move(to: point(0.10, 0.38)); p.addLine(to: point(0.29, 0.18)); p.addLine(to: point(0.48, 0.38))
        p.move(to: point(0.71, 0.18)); p.addLine(to: point(0.71, 0.82))
        p.move(to: point(0.52, 0.62)); p.addLine(to: point(0.71, 0.82)); p.addLine(to: point(0.90, 0.62))
        return p
    }
}

private struct ProviderMark: Shape {
    let service: UsageService
    func path(in rect: CGRect) -> Path {
        let artwork = service == .codex ? ProviderArtwork.codex() : ProviderArtwork.muse()
        let bounds = artwork.boundingRect
        guard bounds.width > 0, bounds.height > 0 else { return Path() }
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        return artwork.applying(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            .applying(CGAffineTransform(scaleX: scale, y: scale))
            .applying(CGAffineTransform(translationX: rect.midX - bounds.width * scale / 2,
                                       y: rect.midY - bounds.height * scale / 2))
    }
}

// Outline data adapted from CodexBar (MIT), ProviderIcon-codex.svg and ProviderIcon-museai.svg.
// Copyright (c) 2026 Peter Steinberger. Full license in Resources/CodexBar-artwork-LICENSE.txt.
// Brand marks remain the property of their respective owners; used solely to identify services.
private enum ProviderArtwork {
    static func codex() -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 83.7733, y: 42.8087))
        p.addCurve(to: CGPoint(x: 84.6807, y: 34.4385), control1: CGPoint(x: 84.6678, y: 40.1149), control2: CGPoint(x: 84.9771, y: 37.2613))
        p.addCurve(to: CGPoint(x: 82.0544, y: 26.4394), control1: CGPoint(x: 84.3843, y: 31.6156), control2: CGPoint(x: 83.489, y: 28.8885))
        p.addCurve(to: CGPoint(x: 60.3548, y: 16.7725), control1: CGPoint(x: 77.6908, y: 18.8436), control2: CGPoint(x: 68.9203, y: 14.9365))
        p.addCurve(to: CGPoint(x: 51.5864, y: 11.0673), control1: CGPoint(x: 57.9831, y: 14.1344), control2: CGPoint(x: 54.9591, y: 12.1668))
        p.addCurve(to: CGPoint(x: 41.1402, y: 10.5084), control1: CGPoint(x: 48.2137, y: 9.96772), control2: CGPoint(x: 44.611, y: 9.77498))
        p.addCurve(to: CGPoint(x: 31.8132, y: 15.2455), control1: CGPoint(x: 37.6694, y: 11.2418), control2: CGPoint(x: 34.4527, y: 12.8755))
        p.addCurve(to: CGPoint(x: 26.1024, y: 24.0103), control1: CGPoint(x: 29.1736, y: 17.6155), control2: CGPoint(x: 27.204, y: 20.6383))
        p.addCurve(to: CGPoint(x: 18.3958, y: 27.405), control1: CGPoint(x: 23.3212, y: 24.5806), control2: CGPoint(x: 20.6938, y: 25.738))
        p.addCurve(to: CGPoint(x: 12.7765, y: 33.6772), control1: CGPoint(x: 16.0977, y: 29.0721), control2: CGPoint(x: 14.1819, y: 31.2104))
        p.addCurve(to: CGPoint(x: 15.2527, y: 57.3327), control1: CGPoint(x: 8.36538, y: 41.2609), control2: CGPoint(x: 9.3669, y: 50.8267))
        p.addCurve(to: CGPoint(x: 14.3361, y: 65.7012), control1: CGPoint(x: 14.3549, y: 60.0251), control2: CGPoint(x: 14.0424, y: 62.8782))
        p.addCurve(to: CGPoint(x: 16.9558, y: 73.7017), control1: CGPoint(x: 14.6298, y: 68.5241), control2: CGPoint(x: 15.523, y: 71.2518))
        p.addCurve(to: CGPoint(x: 38.6712, y: 83.3686), control1: CGPoint(x: 21.325, y: 81.3002), control2: CGPoint(x: 30.1011, y: 85.207))
        p.addCurve(to: CGPoint(x: 45.4623, y: 88.3416), control1: CGPoint(x: 40.5554, y: 85.4904), control2: CGPoint(x: 42.8707, y: 87.1858))
        p.addCurve(to: CGPoint(x: 53.6999, y: 90.0713), control1: CGPoint(x: 48.0539, y: 89.4975), control2: CGPoint(x: 50.8622, y: 90.0871))
        p.addCurve(to: CGPoint(x: 72.9393, y: 76.0515), control1: CGPoint(x: 62.4793, y: 90.079), control2: CGPoint(x: 70.2575, y: 84.4114))
        p.addCurve(to: CGPoint(x: 80.6449, y: 72.6555), control1: CGPoint(x: 75.7201, y: 75.4802), control2: CGPoint(x: 78.347, y: 74.3225))
        p.addCurve(to: CGPoint(x: 86.2649, y: 66.3846), control1: CGPoint(x: 82.9427, y: 70.9886), control2: CGPoint(x: 84.8587, y: 68.8507))
        p.addCurve(to: CGPoint(x: 83.7733, y: 42.8087), control1: CGPoint(x: 90.6227, y: 58.8145), control2: CGPoint(x: 89.6172, y: 49.3005))
        p.closeSubpath()
        p.move(to: CGPoint(x: 53.6999, y: 84.8356))
        p.addCurve(to: CGPoint(x: 44.1116, y: 81.3661), control1: CGPoint(x: 50.1955, y: 84.8411), control2: CGPoint(x: 46.801, y: 83.6129))
        p.addLine(to: CGPoint(x: 44.5848, y: 81.098))
        p.addLine(to: CGPoint(x: 60.5123, y: 71.9043))
        p.addCurve(to: CGPoint(x: 61.4674, y: 70.942), control1: CGPoint(x: 60.9087, y: 71.6718), control2: CGPoint(x: 61.2379, y: 71.3402))
        p.addCurve(to: CGPoint(x: 61.8215, y: 69.6333), control1: CGPoint(x: 61.6969, y: 70.5439), control2: CGPoint(x: 61.8189, y: 70.0929))
        p.addLine(to: CGPoint(x: 61.8215, y: 47.1769))
        p.addLine(to: CGPoint(x: 68.5553, y: 51.072))
        p.addCurve(to: CGPoint(x: 68.6814, y: 51.2456), control1: CGPoint(x: 68.6225, y: 51.1063), control2: CGPoint(x: 68.6694, y: 51.1707))
        p.addLine(to: CGPoint(x: 68.6814, y: 69.854))
        p.addCurve(to: CGPoint(x: 53.6999, y: 84.8356), control1: CGPoint(x: 68.6641, y: 78.1208), control2: CGPoint(x: 61.9667, y: 84.8183))
        p.closeSubpath()
        p.move(to: CGPoint(x: 21.4977, y: 71.0843))
        p.addCurve(to: CGPoint(x: 19.7156, y: 61.0386), control1: CGPoint(x: 19.7402, y: 68.0497), control2: CGPoint(x: 19.1092, y: 64.4925))
        p.addLine(to: CGPoint(x: 20.1885, y: 61.3225))
        p.addLine(to: CGPoint(x: 36.1321, y: 70.5165))
        p.addCurve(to: CGPoint(x: 37.4331, y: 70.87), control1: CGPoint(x: 36.5266, y: 70.748), control2: CGPoint(x: 36.9757, y: 70.87))
        p.addCurve(to: CGPoint(x: 38.7341, y: 70.5165), control1: CGPoint(x: 37.8905, y: 70.87), control2: CGPoint(x: 38.3396, y: 70.748))
        p.addLine(to: CGPoint(x: 58.21, y: 59.2883))
        p.addLine(to: CGPoint(x: 58.21, y: 67.0628))
        p.addCurve(to: CGPoint(x: 58.1782, y: 67.1779), control1: CGPoint(x: 58.2081, y: 67.1031), control2: CGPoint(x: 58.1973, y: 67.1424))
        p.addCurve(to: CGPoint(x: 58.0996, y: 67.2678), control1: CGPoint(x: 58.1591, y: 67.2134), control2: CGPoint(x: 58.1322, y: 67.2441))
        p.addLine(to: CGPoint(x: 41.9671, y: 76.5722))
        p.addCurve(to: CGPoint(x: 21.4977, y: 71.0843), control1: CGPoint(x: 34.798, y: 80.7022), control2: CGPoint(x: 25.6388, y: 78.2463))
        p.closeSubpath()
        p.move(to: CGPoint(x: 17.3026, y: 36.3898))
        p.addCurve(to: CGPoint(x: 25.1878, y: 29.8138), control1: CGPoint(x: 19.0723, y: 33.3357), control2: CGPoint(x: 21.8655, y: 31.0062))
        p.addLine(to: CGPoint(x: 25.1878, y: 48.7376))
        p.addCurve(to: CGPoint(x: 25.5261, y: 50.042), control1: CGPoint(x: 25.1818, y: 49.1949), control2: CGPoint(x: 25.2986, y: 49.6453))
        p.addCurve(to: CGPoint(x: 26.4809, y: 50.9928), control1: CGPoint(x: 25.7535, y: 50.4387), control2: CGPoint(x: 26.0833, y: 50.7671))
        p.addLine(to: CGPoint(x: 45.8622, y: 62.1739))
        p.addLine(to: CGPoint(x: 39.1283, y: 66.069))
        p.addCurve(to: CGPoint(x: 39.0101, y: 66.0984), control1: CGPoint(x: 39.0919, y: 66.0883), control2: CGPoint(x: 39.0513, y: 66.0984))
        p.addCurve(to: CGPoint(x: 38.8919, y: 66.069), control1: CGPoint(x: 38.9689, y: 66.0984), control2: CGPoint(x: 38.9283, y: 66.0883))
        p.addLine(to: CGPoint(x: 22.7908, y: 56.7809))
        p.addCurve(to: CGPoint(x: 17.3026, y: 36.3112), control1: CGPoint(x: 15.6359, y: 52.6337), control2: CGPoint(x: 13.1822, y: 43.4816))
        p.addLine(to: CGPoint(x: 17.3026, y: 36.3898))
        p.closeSubpath()
        p.move(to: CGPoint(x: 72.624, y: 49.2426))
        p.addLine(to: CGPoint(x: 53.1792, y: 37.9512))
        p.addLine(to: CGPoint(x: 59.8976, y: 34.0718))
        p.addCurve(to: CGPoint(x: 60.016, y: 34.0423), control1: CGPoint(x: 59.9341, y: 34.0524), control2: CGPoint(x: 59.9747, y: 34.0423))
        p.addCurve(to: CGPoint(x: 60.1344, y: 34.0718), control1: CGPoint(x: 60.0573, y: 34.0423), control2: CGPoint(x: 60.0979, y: 34.0524))
        p.addLine(to: CGPoint(x: 76.2355, y: 43.3761))
        p.addCurve(to: CGPoint(x: 82.0221, y: 49.4065), control1: CGPoint(x: 78.6973, y: 44.7966), control2: CGPoint(x: 80.7043, y: 46.8882))
        p.addCurve(to: CGPoint(x: 83.6775, y: 57.5985), control1: CGPoint(x: 83.3398, y: 51.9249), control2: CGPoint(x: 83.914, y: 54.7661))
        p.addCurve(to: CGPoint(x: 80.6867, y: 65.4027), control1: CGPoint(x: 83.4411, y: 60.431), control2: CGPoint(x: 82.4038, y: 63.1377))
        p.addCurve(to: CGPoint(x: 73.9803, y: 70.3901), control1: CGPoint(x: 78.9696, y: 67.6677), control2: CGPoint(x: 76.6436, y: 69.3975))
        p.addLine(to: CGPoint(x: 73.9803, y: 51.466))
        p.addCurve(to: CGPoint(x: 73.5962, y: 50.1749), control1: CGPoint(x: 73.9663, y: 51.0096), control2: CGPoint(x: 73.834, y: 50.5647))
        p.addCurve(to: CGPoint(x: 72.624, y: 49.2426), control1: CGPoint(x: 73.3584, y: 49.7851), control2: CGPoint(x: 73.0234, y: 49.4638))
        p.closeSubpath()
        p.move(to: CGPoint(x: 79.3261, y: 39.1657))
        p.addLine(to: CGPoint(x: 78.8529, y: 38.8815))
        p.addLine(to: CGPoint(x: 62.9411, y: 29.6089))
        p.addCurve(to: CGPoint(x: 61.6322, y: 29.2532), control1: CGPoint(x: 62.5442, y: 29.376), control2: CGPoint(x: 62.0924, y: 29.2532))
        p.addCurve(to: CGPoint(x: 60.3233, y: 29.6089), control1: CGPoint(x: 61.172, y: 29.2532), control2: CGPoint(x: 60.7202, y: 29.376))
        p.addLine(to: CGPoint(x: 40.8629, y: 40.8374))
        p.addLine(to: CGPoint(x: 40.8629, y: 33.0628))
        p.addCurve(to: CGPoint(x: 40.882, y: 32.9473), control1: CGPoint(x: 40.8587, y: 33.0233), control2: CGPoint(x: 40.8654, y: 32.9834))
        p.addCurve(to: CGPoint(x: 40.9575, y: 32.8579), control1: CGPoint(x: 40.8987, y: 32.9113), control2: CGPoint(x: 40.9248, y: 32.8803))
        p.addLine(to: CGPoint(x: 57.0586, y: 23.5692))
        p.addCurve(to: CGPoint(x: 65.193, y: 21.5811), control1: CGPoint(x: 59.5263, y: 22.1476), control2: CGPoint(x: 62.3478, y: 21.458))
        p.addCurve(to: CGPoint(x: 73.1253, y: 24.2642), control1: CGPoint(x: 68.0382, y: 21.7042), control2: CGPoint(x: 70.7896, y: 22.6348))
        p.addCurve(to: CGPoint(x: 78.3825, y: 30.782), control1: CGPoint(x: 75.461, y: 25.8936), control2: CGPoint(x: 77.2845, y: 28.1543))
        p.addCurve(to: CGPoint(x: 79.3257, y: 39.1025), control1: CGPoint(x: 79.4806, y: 33.4097), control2: CGPoint(x: 79.8077, y: 36.2957))
        p.addLine(to: CGPoint(x: 79.3257, y: 39.1657))
        p.addLine(to: CGPoint(x: 79.3261, y: 39.1657))
        p.closeSubpath()
        p.move(to: CGPoint(x: 37.1888, y: 52.9484))
        p.addLine(to: CGPoint(x: 30.455, y: 49.069))
        p.addCurve(to: CGPoint(x: 30.3707, y: 48.9884), control1: CGPoint(x: 30.4213, y: 49.0487), control2: CGPoint(x: 30.3925, y: 49.0212))
        p.addCurve(to: CGPoint(x: 30.3286, y: 48.8797), control1: CGPoint(x: 30.3488, y: 48.9557), control2: CGPoint(x: 30.3345, y: 48.9186))
        p.addLine(to: CGPoint(x: 30.3286, y: 30.3188))
        p.addCurve(to: CGPoint(x: 32.6761, y: 22.2822), control1: CGPoint(x: 30.3323, y: 27.4714), control2: CGPoint(x: 31.1466, y: 24.6839))
        p.addCurve(to: CGPoint(x: 38.9661, y: 16.7564), control1: CGPoint(x: 34.2057, y: 19.8805), control2: CGPoint(x: 36.3874, y: 17.9639))
        p.addCurve(to: CGPoint(x: 47.2381, y: 15.4636), control1: CGPoint(x: 41.5448, y: 15.549), control2: CGPoint(x: 44.4139, y: 15.1005))
        p.addCurve(to: CGPoint(x: 54.9141, y: 18.8067), control1: CGPoint(x: 50.0622, y: 15.8267), control2: CGPoint(x: 52.7247, y: 16.9862))
        p.addLine(to: CGPoint(x: 54.4409, y: 19.0748))
        p.addLine(to: CGPoint(x: 38.5134, y: 28.2686))
        p.addCurve(to: CGPoint(x: 37.5584, y: 29.2308), control1: CGPoint(x: 38.117, y: 28.5011), control2: CGPoint(x: 37.7879, y: 28.8327))
        p.addCurve(to: CGPoint(x: 37.2045, y: 30.5395), control1: CGPoint(x: 37.329, y: 29.629), control2: CGPoint(x: 37.207, y: 30.0799))
        p.addLine(to: CGPoint(x: 37.1888, y: 52.9487))
        p.addLine(to: CGPoint(x: 37.1888, y: 52.9484))
        p.closeSubpath()
        p.move(to: CGPoint(x: 40.8472, y: 45.0632))
        p.addLine(to: CGPoint(x: 49.5209, y: 40.0643))
        p.addLine(to: CGPoint(x: 58.21, y: 45.0635))
        p.addLine(to: CGPoint(x: 58.21, y: 55.0615))
        p.addLine(to: CGPoint(x: 49.5523, y: 60.0608))
        p.addLine(to: CGPoint(x: 40.8632, y: 55.0615))
        p.addLine(to: CGPoint(x: 40.8472, y: 45.0632))
        p.closeSubpath()
        return p
    }
    static func muse() -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 24.6257, y: 16.1214))
        p.addCurve(to: CGPoint(x: 30.8187, y: 23.3643), control1: CGPoint(x: 28.2365, y: 16.1214), control2: CGPoint(x: 30.8187, y: 18.9408))
        p.addCurve(to: CGPoint(x: 28.9225, y: 40.2466), control1: CGPoint(x: 30.8185, y: 27.7868), control2: CGPoint(x: 30.1055, y: 31.7765))
        p.addCurve(to: CGPoint(x: 26.0132, y: 59.0088), control1: CGPoint(x: 28.0743, y: 46.1813), control2: CGPoint(x: 26.62, y: 55.2418))
        p.addCurve(to: CGPoint(x: 30.3914, y: 50.5982), control1: CGPoint(x: 27.1782, y: 56.7815), control2: CGPoint(x: 29.9074, y: 51.5757))
        p.addCurve(to: CGPoint(x: 43.7826, y: 26.0254), control1: CGPoint(x: 36.1081, y: 39.061), control2: CGPoint(x: 42.0657, y: 28.7544))
        p.addCurve(to: CGPoint(x: 51.1597, y: 20.9229), control1: CGPoint(x: 46.0594, y: 22.382), control2: CGPoint(x: 48.062, y: 20.9229))
        p.addCurve(to: CGPoint(x: 55.6315, y: 22.819), control1: CGPoint(x: 52.7685, y: 20.923), control2: CGPoint(x: 54.6826, y: 21.7357))
        p.addCurve(to: CGPoint(x: 57.1411, y: 29.244), control1: CGPoint(x: 56.9178, y: 24.2895), control2: CGPoint(x: 57.1859, y: 26.6602))
        p.addCurve(to: CGPoint(x: 55.8553, y: 46.5698), control1: CGPoint(x: 57.0738, y: 33.2073), control2: CGPoint(x: 56.5599, y: 39.5264))
        p.addCurve(to: CGPoint(x: 54.5288, y: 60.4004), control1: CGPoint(x: 55.5416, y: 49.7057), control2: CGPoint(x: 54.9365, y: 56.1066))
        p.addCurve(to: CGPoint(x: 67.6921, y: 37.6058), control1: CGPoint(x: 58.1883, y: 53.8532), control2: CGPoint(x: 64.9609, y: 41.8109))
        p.addCurve(to: CGPoint(x: 75.6836, y: 31.5796), control1: CGPoint(x: 70.0727, y: 33.9402), control2: CGPoint(x: 72.466, y: 31.5797))
        p.addCurve(to: CGPoint(x: 81.6772, y: 38.7573), control1: CGPoint(x: 78.4595, y: 31.5796), control2: CGPoint(x: 81.8809, y: 33.5416))
        p.addCurve(to: CGPoint(x: 79.7607, y: 70.7479), control1: CGPoint(x: 81.3774, y: 46.4556), control2: CGPoint(x: 80.2673, y: 63.2232))
        p.addCurve(to: CGPoint(x: 89.3148, y: 55.6966), control1: CGPoint(x: 83.1662, y: 65.7913), control2: CGPoint(x: 87.6377, y: 58.4543))
        p.addCurve(to: CGPoint(x: 95.3898, y: 50.5778), control1: CGPoint(x: 91.0104, y: 52.908), control2: CGPoint(x: 92.75, y: 50.6542))
        p.addCurve(to: CGPoint(x: 99.9959, y: 55.1839), control1: CGPoint(x: 98.0987, y: 50.4995), control2: CGPoint(x: 99.913, y: 52.341))
        p.addCurve(to: CGPoint(x: 96.1344, y: 64.856), control1: CGPoint(x: 100.078, y: 58.0277), control2: CGPoint(x: 98.3835, y: 61.2256))
        p.addCurve(to: CGPoint(x: 87.6383, y: 76.9491), control1: CGPoint(x: 93.6937, y: 68.7957), control2: CGPoint(x: 90.9621, y: 73.0123))
        p.addCurve(to: CGPoint(x: 76.5991, y: 83.8786), control1: CGPoint(x: 84.3148, y: 80.8856), control2: CGPoint(x: 81.2604, y: 83.8782))
        p.addCurve(to: CGPoint(x: 69.283, y: 76.0254), control1: CGPoint(x: 72.4243, y: 83.8786), control2: CGPoint(x: 69.4869, y: 81.1043))
        p.addCurve(to: CGPoint(x: 70.0602, y: 63.1673), control1: CGPoint(x: 69.1768, y: 73.364), control2: CGPoint(x: 69.6804, y: 67.6405))
        p.addCurve(to: CGPoint(x: 71.403, y: 49.6786), control1: CGPoint(x: 70.5, y: 57.9875), control2: CGPoint(x: 71.0315, y: 52.9861))
        p.addCurve(to: CGPoint(x: 56.5348, y: 75.9603), control1: CGPoint(x: 67.7337, y: 56.3979), control2: CGPoint(x: 60.0101, y: 70.4676))
        p.addCurve(to: CGPoint(x: 47.8882, y: 83.2275), control1: CGPoint(x: 53.1343, y: 81.3339), control2: CGPoint(x: 51.4774, y: 83.2269))
        p.addCurve(to: CGPoint(x: 42.6717, y: 76.7497), control1: CGPoint(x: 44.2977, y: 83.2275), control2: CGPoint(x: 42.7226, y: 80.6416))
        p.addCurve(to: CGPoint(x: 46.8587, y: 38.737), control1: CGPoint(x: 42.6142, y: 72.5285), control2: CGPoint(x: 45.7852, y: 47.1821))
        p.addCurve(to: CGPoint(x: 38.1551, y: 57.0435), control1: CGPoint(x: 45.1183, y: 42.4616), control2: CGPoint(x: 40.839, y: 51.6056))
        p.addCurve(to: CGPoint(x: 28.0436, y: 76.6357), control1: CGPoint(x: 35.5587, y: 62.3055), control2: CGPoint(x: 31.204, y: 71.3978))
        p.addCurve(to: CGPoint(x: 19.4173, y: 83.2275), control1: CGPoint(x: 25.7668, y: 80.4094), control2: CGPoint(x: 23.2092, y: 83.2273))
        p.addCurve(to: CGPoint(x: 13.4847, y: 76.5788), control1: CGPoint(x: 15.6252, y: 83.2275), control2: CGPoint(x: 13.4847, y: 80.6784))
        p.addCurve(to: CGPoint(x: 15.9465, y: 57.1777), control1: CGPoint(x: 13.4847, y: 72.4794), control2: CGPoint(x: 14.6716, y: 65.6492))
        p.addCurve(to: CGPoint(x: 18.1315, y: 43.8761), control1: CGPoint(x: 16.5839, y: 53.0781), control2: CGPoint(x: 17.3108, y: 48.6133))
        p.addCurve(to: CGPoint(x: 20.4183, y: 30.7129), control1: CGPoint(x: 18.7324, y: 40.448), control2: CGPoint(x: 19.7764, y: 34.4169))
        p.addCurve(to: CGPoint(x: 10.6567, y: 45.8903), control1: CGPoint(x: 17.502, y: 35.2539), control2: CGPoint(x: 12.2536, y: 43.4278))
        p.addCurve(to: CGPoint(x: 4.64681, y: 50.6266), control1: CGPoint(x: 8.88113, y: 48.6291), control2: CGPoint(x: 7.28747, y: 50.626))
        p.addCurve(to: CGPoint(x: 0, y: 45.7113), control1: CGPoint(x: 1.7329, y: 50.6266), control2: CGPoint(x: 0.000532901, y: 48.3522))
        p.addCurve(to: CGPoint(x: 3.52376, y: 37.4512), control1: CGPoint(x: 0, y: 43.0703), control2: CGPoint(x: 1.34323, y: 41.0344))
        p.addCurve(to: CGPoint(x: 14.1154, y: 23.2747), control1: CGPoint(x: 6.32403, y: 32.8465), control2: CGPoint(x: 11.3578, y: 26.57))
        p.addCurve(to: CGPoint(x: 24.6257, y: 16.1214), control1: CGPoint(x: 17.3656, y: 19.3912), control2: CGPoint(x: 20.6139, y: 16.1219))
        p.closeSubpath()
        return p
    }
}
