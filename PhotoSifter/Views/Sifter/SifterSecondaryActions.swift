import SwiftUI

/// Bottom action row in the sifter. Three slots:
///  - left: skip
///  - middle: apply (forever mode only; pass `nil` to leave empty)
///  - right: revert
struct SifterSecondaryActions: View {
    struct ApplyConfig {
        let deleteCount: Int
        let keepCount: Int
        let isEnabled: Bool
        let action: () -> Void
        var compressCount = 0
    }

    let onSkip: () -> Void
    let isSkipEnabled: Bool
    let apply: ApplyConfig?
    let onRevert: () -> Void
    let isRevertEnabled: Bool
    @Environment(\.swipeHint) private var swipeHint

    /// The first-run hint takes the middle slot until there is something to apply.
    private var showsHint: Bool {
        swipeHint.isActive && apply?.isEnabled != true
    }

    var body: some View {
        AppGlassGroup {
        HStack(alignment: .center, spacing: 12) {
            sideButton(
                icon: "arrow.up",
                accessibilityLabel: "Skip photo",
                isEnabled: isSkipEnabled,
                action: onSkip,
                enabledTint: .appForeground
            )
            .accessibilityIdentifier("skipButton")

            if showsHint {
                Spacer(minLength: 8)
                SwipeHintView()
                    .opacity(swipeHint.isDimmed ? 0 : 1)
                    .animation(.easeOut(duration: 0.2), value: swipeHint.isDimmed)
                    .transition(.opacity)
                Spacer(minLength: 8)
            } else if let apply {
                Spacer(minLength: 8)
                applyButton(apply)
                    .accessibilityIdentifier("applyButton")
                Spacer(minLength: 8)
            } else {
                Spacer()
            }

            RevertButton(isEnabled: isRevertEnabled, action: onRevert)
                .accessibilityIdentifier("revertButton")
        }
        }
    }

    private func sideButton(
        icon: String,
        accessibilityLabel: String,
        isEnabled: Bool,
        action: @escaping () -> Void,
        enabledTint: Color = .appBackground
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3.weight(.heavy))
                .foregroundStyle(isEnabled ? enabledTint : Color.appForeground.opacity(0.3))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 50, height: 50)
                .appGlass(in: Circle(), interactive: false)
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(!isEnabled)
        .accessibilityLabel(accessibilityLabel)
    }

    private func applyButton(_ config: ApplyConfig) -> some View {
        Button(action: config.action) {
            HStack(spacing: 8) {
                Text("Apply")
                if config.isEnabled {
                    if config.deleteCount > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "trash.fill")
                                .font(.system(.caption, weight: .semibold))
                            Text("\(config.deleteCount)")
                                .monospacedDigit()
                        }
                    }
                    if config.compressCount > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: VideoSymbol.compress)
                                .font(.system(.caption, weight: .semibold))
                            Text("\(config.compressCount)")
                                .monospacedDigit()
                        }
                    }
                    if config.keepCount > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(.caption, weight: .semibold))
                            Text("\(config.keepCount)")
                                .monospacedDigit()
                        }
                    }
                }
            }
            .font(.system(.subheadline, design: .rounded, weight: .semibold))
            .foregroundStyle(config.isEnabled ? Color.appOnKeep : Color.appForeground.opacity(0.3))
            .padding(.horizontal, 20)
            .frame(minHeight: 50)
            .background(
                LinearGradient(
                    colors: [.appKeepFill, .appKeepDeep],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .opacity(config.isEnabled ? 1 : 0),
                in: Capsule(style: .continuous)
            )
            .appGlass(in: Capsule(style: .continuous), interactive: false)
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(!config.isEnabled)
        .animation(.easeOut(duration: 0.2), value: config.isEnabled)
    }
}

/// Undo side-button, with the PressScaleButtonStyle press-in shared with
/// skip and apply.
private struct RevertButton: View {
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.uturn.backward")
                .font(.title3.weight(.heavy))
                .foregroundStyle(isEnabled ? Color.appRevert : Color.appForeground.opacity(0.3))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 50, height: 50)
                .appGlass(in: Circle(), interactive: false)
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(!isEnabled)
        .accessibilityLabel("Undo")
    }
}
