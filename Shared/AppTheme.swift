import SwiftUI

public enum StageTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case oledBlack
    case midnightAura
    case sakuraDream
    case deepOcean
    case starryNight

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .oledBlack: return "OLED"
        case .midnightAura: return "Aura"
        case .sakuraDream: return "Sakura"
        case .deepOcean: return "Ocean"
        case .starryNight: return "Starry"
        }
    }

    public var accentColor: Color {
        switch self {
        case .oledBlack: return .cyan
        case .midnightAura: return Color(red: 0.62, green: 0.56, blue: 1.0)
        case .sakuraDream: return Color(red: 1.0, green: 0.56, blue: 0.76)
        case .deepOcean: return Color(red: 0.32, green: 0.78, blue: 1.0)
        case .starryNight: return Color(red: 0.98, green: 0.84, blue: 0.45)
        }
    }

    @ViewBuilder
    public var backgroundView: some View {
        switch self {
        case .oledBlack:
            Color.black
        case .midnightAura:
            RadialGradient(
                colors: [
                    Color(red: 0.20, green: 0.14, blue: 0.38),
                    Color(red: 0.06, green: 0.06, blue: 0.14),
                    Color.black
                ],
                center: .center,
                startRadius: 10,
                endRadius: 240
            )
        case .sakuraDream:
            LinearGradient(
                colors: [
                    Color(red: 0.28, green: 0.12, blue: 0.24),
                    Color(red: 0.16, green: 0.10, blue: 0.24),
                    Color(red: 0.06, green: 0.05, blue: 0.11)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .deepOcean:
            LinearGradient(
                colors: [
                    Color(red: 0.05, green: 0.22, blue: 0.36),
                    Color(red: 0.03, green: 0.10, blue: 0.22),
                    Color.black
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .starryNight:
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.04, green: 0.06, blue: 0.18),
                        Color(red: 0.08, green: 0.05, blue: 0.16),
                        Color.black
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                StarfieldLayer()
            }
        }
    }
}

private struct StarfieldLayer: View {
    private let stars: [(x: CGFloat, y: CGFloat, size: CGFloat, opacity: Double)] = [
        (0.14, 0.12, 2.0, 0.8), (0.82, 0.15, 2.5, 0.9), (0.34, 0.22, 1.5, 0.6),
        (0.68, 0.28, 2.0, 0.7), (0.18, 0.42, 1.8, 0.5), (0.88, 0.46, 2.2, 0.85),
        (0.25, 0.72, 1.5, 0.6), (0.76, 0.78, 2.0, 0.75), (0.50, 0.10, 2.8, 0.95),
        (0.10, 0.86, 2.0, 0.65), (0.90, 0.88, 1.8, 0.7), (0.45, 0.85, 1.5, 0.55)
    ]

    var body: some View {
        GeometryReader { geo in
            ForEach(0..<stars.count, id: \.self) { i in
                let s = stars[i]
                Circle()
                    .fill(Color.white.opacity(s.opacity))
                    .frame(width: s.size, height: s.size)
                    .position(x: geo.size.width * s.x, y: geo.size.height * s.y)
            }
        }
        .allowsHitTesting(false)
    }
}
