import SwiftUI

/// Full-screen frosted glass page background: soft magenta and cyan light
/// under a thin material. Static (no animation, no blur filter), so it costs
/// one material pass. Reduce Transparency falls back to plain `appBackground`.
struct GlassBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private struct Glow {
        let color: Color
        let center: UnitPoint
        let radiusFactor: CGFloat
        let opacity: Double
    }

    private static let glows: [Glow] = [
        Glow(color: .appDelete, center: UnitPoint(x: 0.95, y: 0.08), radiusFactor: 0.75, opacity: 0.26),
        Glow(color: .appKeep, center: UnitPoint(x: 0.05, y: 0.92), radiusFactor: 0.8, opacity: 0.24),
        Glow(color: .appKeep, center: UnitPoint(x: 0.9, y: 0.6), radiusFactor: 0.4, opacity: 0.12),
        Glow(color: .appDelete, center: UnitPoint(x: 0.1, y: 0.35), radiusFactor: 0.35, opacity: 0.10),
    ]

    var body: some View {
        Group {
            if reduceTransparency {
                Color.appBackground
            } else {
                glass
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var glass: some View {
        ZStack {
            Color.appBackground
            GeometryReader { proxy in
                let side = max(proxy.size.width, proxy.size.height)
                ForEach(Self.glows.indices, id: \.self) { index in
                    glowLayer(Self.glows[index], side: side)
                }
            }
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(
                colors: [Color.white.opacity(0.05), .clear],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.35)
            )
        }
    }

    private func glowLayer(_ glow: Glow, side: CGFloat) -> some View {
        RadialGradient(
            colors: [glow.color.opacity(glow.opacity), glow.color.opacity(0)],
            center: glow.center,
            startRadius: 0,
            endRadius: side * glow.radiusFactor
        )
    }
}

#Preview {
    ZStack {
        GlassBackdrop()
        Text("FlickPic").font(.largeTitle.bold()).foregroundStyle(.appForeground)
    }
}
