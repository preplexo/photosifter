import AVFoundation
import AVKit
import SwiftUI
import UIKit

enum VideoSymbol {
    static let compress = "arrow.down.right.and.arrow.up.left"
    static let delete = "trash.fill"
    static let keep = "checkmark.circle.fill"
    static let play = "play.fill"
    static let fullScreen = "arrow.up.left.and.arrow.down.right"
    static let unavailable = "icloud.slash"
    static let muted = "speaker.slash.fill"
    static let unmuted = "speaker.wave.2.fill"
    static let close = "xmark"
}

enum VideoActionName {
    static let compress = String(localized: "Compress")
}

extension VideoDecision {
    /// Compress is the space-saving choice, so it wears the "space saved" lime.
    static let compressTint = Color.appAccent
}

// MARK: - Player inside the card

/// The video itself, drawn over the card's poster frame. Tap to play or pause.
/// No system controls, so the card can still be flicked.
struct VideoCardPlayer: View {
    let player: AVPlayer?
    let isPlaying: Bool
    let isMuted: Bool
    let isUnavailable: Bool
    let qualitySample: VideoSifterViewModel.QualitySampleState
    let onToggle: () -> Void
    let onToggleMute: () -> Void
    let onFullScreen: () -> Void

    private static let playButtonSide: CGFloat = 64
    private static let fullScreenButtonSide: CGFloat = 40
    private static let fullScreenButtonInset: CGFloat = 12

    var body: some View {
        ZStack {
            if let player {
                PlayerLayerView(player: player)
            }
            if isUnavailable {
                Label("Not on this iPhone", systemImage: VideoSymbol.unavailable)
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .appGlass(in: Capsule(style: .continuous), interactive: false)
            } else if player != nil, !isPlaying {
                Image(systemName: VideoSymbol.play)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: Self.playButtonSide, height: Self.playButtonSide)
                    .appGlass(in: Circle(), interactive: false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: isPlaying)
        .contentShape(Rectangle())
        .onTapGesture(perform: onToggle)
        .accessibilityElement()
        .accessibilityLabel(isPlaying ? String(localized: "Pause video") : String(localized: "Play video"))
        .accessibilityAddTraits(.isButton)
        .overlay(alignment: .topLeading) {
            if qualitySample != .none {
                HStack(spacing: 6) {
                    if qualitySample == .preparing {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    }
                    Text(qualitySample == .preparing
                         ? String(localized: "Making quality sample")
                         : String(localized: "Quality sample"))
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 12)
                .frame(height: Self.fullScreenButtonSide)
                .appGlass(in: Capsule(style: .continuous), interactive: false)
                .padding(Self.fullScreenButtonInset)
                .allowsHitTesting(false)
                .transition(.opacity)
                .accessibilityIdentifier("videoQualitySampleBadge")
            }
        }
        .animation(.easeOut(duration: 0.2), value: qualitySample)
        .overlay(alignment: .topTrailing) {
            if player != nil, !isUnavailable {
                VStack(spacing: 0) {
                    circleButton(symbol: VideoSymbol.fullScreen, action: onFullScreen)
                        .accessibilityLabel(String(localized: "Full screen"))
                        .accessibilityIdentifier("videoFullScreenButton")
                    circleButton(symbol: isMuted ? VideoSymbol.muted : VideoSymbol.unmuted, action: onToggleMute)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityLabel(isMuted ? String(localized: "Unmute") : String(localized: "Mute"))
                        .accessibilityIdentifier("videoMuteButton")
                }
            }
        }
    }

    private func circleButton(symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(.footnote, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: Self.fullScreenButtonSide, height: Self.fullScreenButtonSide)
                .appGlass(in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleButtonStyle())
        .padding(Self.fullScreenButtonInset)
    }
}

private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.playerLayer?.videoGravity = .resizeAspect
        view.playerLayer?.player = player
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {
        if view.playerLayer?.player !== player { view.playerLayer?.player = player }
    }
}

// MARK: - Segment bar

/// Glass capsule with one cyan-filled choice, for the resolution and frame rate caps.
struct GlassSegmentBar<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let label: String
        var id: Value { value }
    }

    let title: String
    let options: [Option]
    let selection: Value
    let onSelect: (Value) -> Void

    private static var segmentHeight: CGFloat { 36 }
    private static var inset: CGFloat { 3 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                let isSelected = option.value == selection
                Button {
                    guard !isSelected else { return }
                    HapticManager.shared.playTick()
                    onSelect(option.value)
                } label: {
                    Text(option.label)
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(isSelected ? Color.appOnKeep : Color.appForeground)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: Self.segmentHeight)
                        .background(isSelected ? Color.appKeepFill : Color.clear, in: Capsule(style: .continuous))
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(PressScaleButtonStyle())
                .accessibilityLabel("\(title), \(option.label)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(Self.inset)
        .appGlass(in: Capsule(style: .continuous), interactive: false)
        .animation(.snappy(duration: 0.2), value: selection)
    }
}

// MARK: - Compress / Delete / Keep

/// The three choices for the current video. Compress sits on the left and Keep
/// on the right, the same sides as the flick.
struct VideoActionButtons: View {
    let savedBytes: Int64?
    let canCompress: Bool
    let onCompress: () -> Void
    let onDelete: () -> Void
    let onKeep: () -> Void

    private static let height: CGFloat = 54

    var body: some View {
        AppGlassGroup {
            HStack(spacing: 10) {
                button(
                    title: VideoActionName.compress,
                    detail: canCompress ? savedBytes.map { "−\(VideoFormat.bytes($0))" } : nil,
                    symbol: VideoSymbol.compress,
                    tint: .appForeground,
                    isEnabled: canCompress,
                    action: onCompress
                )
                .accessibilityIdentifier("videoCompressButton")
                button(
                    title: CardActionName.delete,
                    detail: nil,
                    symbol: VideoSymbol.delete,
                    tint: .appDelete,
                    isEnabled: true,
                    action: onDelete
                )
                .accessibilityIdentifier("videoDeleteButton")
                button(
                    title: CardActionName.keep,
                    detail: nil,
                    symbol: VideoSymbol.keep,
                    tint: .appKeep,
                    isEnabled: true,
                    action: onKeep
                )
                .accessibilityIdentifier("videoKeepButton")
            }
        }
    }

    private func button(
        title: String,
        detail: String?,
        symbol: String,
        tint: Color,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(.footnote, weight: .bold))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    if let detail {
                        Text(detail)
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.appAccent)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
            .foregroundStyle(isEnabled ? tint : Color.appForeground.opacity(0.3))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .appGlass(in: Capsule(style: .continuous), interactive: false)
        }
        .buttonStyle(PressScaleButtonStyle())
        .disabled(!isEnabled)
        .animation(.easeOut(duration: 0.2), value: isEnabled)
    }
}

// MARK: - Full screen

/// The system player for the same `AVPlayer`, shown with `.fullScreenCover`.
struct VideoFullScreenPlayer: View {
    let player: AVPlayer
    let onClose: () -> Void

    private static let closeButtonSide: CGFloat = 44

    var body: some View {
        PlayerViewControllerView(player: player)
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack {
                    Button(action: onClose) {
                        Image(systemName: VideoSymbol.close)
                            .font(.system(.body, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: Self.closeButtonSide, height: Self.closeButtonSide)
                            .appGlass(in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(PressScaleButtonStyle())
                    .accessibilityLabel(String(localized: "Close"))
                    .accessibilityIdentifier("videoFullScreenClose")
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
            .background(Color.black.ignoresSafeArea())
            .onAppear {
                VideoOrientation.allowLandscape()
                player.play()
            }
    }
}

private struct PlayerViewControllerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
}

/// The app is portrait-only except while a video plays full screen.
@MainActor
enum VideoOrientation {
    private(set) static var allowsLandscape = false

    static var mask: UIInterfaceOrientationMask { allowsLandscape ? .allButUpsideDown : .portrait }

    static func allowLandscape() {
        allowsLandscape = true
        refreshSupportedOrientations()
    }

    static func lockPortrait() {
        allowsLandscape = false
        refreshSupportedOrientations()
        windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
    }

    private static var windowScene: UIWindowScene? {
        UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
    }

    private static func refreshSupportedOrientations() {
        var controller = windowScene?.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
    }
}

final class AppOrientationDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { VideoOrientation.mask }
    }
}
