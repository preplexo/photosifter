import SwiftUI

extension View {
    /// Liquid Glass on iOS 26, a thin material with a hairline on older systems.
    /// `tint` colours the glass; leave it nil for the clear, neutral look.
    @ViewBuilder
    func appGlass<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(Self.glass(tint: tint, interactive: interactive), in: shape)
        } else {
            self.appFrostedGlass(in: shape, tint: tint)
        }
    }

    func appFrostedGlass<S: InsettableShape>(in shape: S, tint: Color? = nil) -> some View {
        self
            .background {
                shape.fill(.ultraThinMaterial)
                if let tint { shape.fill(tint.opacity(0.35)) }
            }
            .overlay(shape.strokeBorder(Color.appForeground.opacity(0.08), lineWidth: 1))
    }

    @available(iOS 26.0, *)
    private static func glass(tint: Color?, interactive: Bool) -> Glass {
        var glass = Glass.regular
        if let tint { glass = glass.tint(tint) }
        if interactive { glass = glass.interactive() }
        return glass
    }
}

extension View {
    /// Frosted panel with a faint magenta-to-cyan tint and a light rim, so
    /// cards read as glass on the `GlassBackdrop` instead of solid black.
    func appGlassPanel<S: InsettableShape>(in shape: S) -> some View {
        modifier(GlassPanelModifier(shape: shape))
    }
}

/// The fill of `appGlassPanel` alone, for places that take a background
/// view (list rows, scrims).
struct GlassPanelFill: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private enum Tint {
        static let darkOpacity: Double = 0.16
        static let lightOpacity: Double = 0.10
    }

    var body: some View {
        if reduceTransparency {
            Color.appCard
        } else {
            let opacity = colorScheme == .dark ? Tint.darkOpacity : Tint.lightOpacity
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(
                    LinearGradient(
                        colors: [Color.appDelete.opacity(opacity), Color.appKeep.opacity(opacity)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
    }
}

private enum GlassPanelRim {
    static let darkTop: Double = 0.18
    static let darkBottom: Double = 0.04
    static let lightTop: Double = 0.7
    static let lightBottom: Double = 0.2
}

private struct GlassPanelModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        content
            .background(GlassPanelFill().clipShape(shape))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDark ? GlassPanelRim.darkTop : GlassPanelRim.lightTop),
                            Color.white.opacity(isDark ? GlassPanelRim.darkBottom : GlassPanelRim.lightBottom),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            )
    }
}

/// Groups glass shapes so they blend and morph into each other on iOS 26.
/// A plain container on older systems.
struct AppGlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

/// How far a control shrinks while the finger is down. Bigger surfaces move
/// less so a card press doesn't feel like a jump.
enum PressScale {
    static let control: CGFloat = 0.86
    static let thumbnail: CGFloat = 0.9
    static let card: CGFloat = 0.96
}

/// Shared press-down feel for every tappable surface: shrinks on touch-down,
/// springs back on release. Reduce Motion keeps the dim but drops the scale.
struct PressScaleButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = PressScale.control

    func makeBody(configuration: Configuration) -> some View {
        PressScaleBody(configuration: configuration, pressedScale: pressedScale)
    }
}

private struct PressScaleBody: View {
    let configuration: ButtonStyleConfiguration
    let pressedScale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(
                configuration.isPressed
                    ? .easeOut(duration: 0.08)
                    : .spring(response: 0.35, dampingFraction: 0.55),
                value: configuration.isPressed
            )
    }
}

