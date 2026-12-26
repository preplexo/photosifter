import SwiftUI

/// Filmstrip with a handle on each end and a playhead. Dragging a handle trims
/// that end; dragging on the strip moves through the video. Both report the
/// time under the finger so the player can show that frame.
struct VideoTrimBar: View {
    @Binding var start: Double
    @Binding var end: Double
    let duration: Double
    /// Width over height of the video as shown, so each frame keeps its shape.
    let aspectRatio: CGFloat
    let thumbnails: [UIImage?]
    let playhead: Double
    let onScrub: (Double) -> Void
    let onThumbnailCountChange: (Int) -> Void

    static let minimumLength = 1.0
    private static let handleWidth: CGFloat = 20
    private static let handleHitOutset: CGFloat = 12
    private static let barHeight: CGFloat = 56
    private static let cornerRadius: CGFloat = 10
    private static let stripCornerRadius: CGFloat = 4
    private static let accessibilityStep = 1.0
    private static let playheadWidth: CGFloat = 3
    private static let thumbnailFade = Animation.easeOut(duration: 0.2)

    @State private var startDragOrigin: Double?
    @State private var endDragOrigin: Double?

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let track = max(1, geo.size.width - Self.handleWidth * 2)
                let startX = CGFloat(start / safeDuration) * track
                let endX = CGFloat(end / safeDuration) * track

                ZStack(alignment: .leading) {
                    ZStack(alignment: .leading) {
                        filmstrip(track: track)
                            .frame(width: track, height: Self.barHeight)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0).onChanged { value in
                                    let time = Double(value.location.x / track) * safeDuration
                                    onScrub(min(max(start, time), end))
                                }
                            )
                            .accessibilityHidden(true)

                        Color.appBackground.opacity(0.7)
                            .frame(width: startX, height: Self.barHeight)
                            .allowsHitTesting(false)
                        Color.appBackground.opacity(0.7)
                            .frame(width: max(0, track - endX), height: Self.barHeight)
                            .offset(x: endX)
                            .allowsHitTesting(false)
                    }
                    .frame(width: track, height: Self.barHeight, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: Self.stripCornerRadius, style: .continuous))
                    .offset(x: Self.handleWidth)

                    Capsule()
                        .fill(Color.white)
                        .frame(width: Self.playheadWidth, height: Self.barHeight - 10)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                        .offset(x: Self.handleWidth + playheadX(track: track) - Self.playheadWidth / 2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)

                    RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                        .strokeBorder(Color.appKeep, lineWidth: 3)
                        .frame(width: endX - startX + Self.handleWidth * 2, height: Self.barHeight)
                        .offset(x: startX)
                        .allowsHitTesting(false)

                    handle(systemImage: "chevron.compact.left", leading: true)
                        .offset(x: startX)
                        .gesture(drag(origin: $startDragOrigin, current: start, track: track, apply: setStart))
                        .accessibilityLabel(String(localized: "Trim start"))
                        .accessibilityValue(VideoFormat.duration(start))
                        .accessibilityAdjustableAction { direction in
                            setStart(start + (direction == .increment ? Self.accessibilityStep : -Self.accessibilityStep))
                        }

                    handle(systemImage: "chevron.compact.right", leading: false)
                        .offset(x: endX + Self.handleWidth)
                        .gesture(drag(origin: $endDragOrigin, current: end, track: track, apply: setEnd))
                        .accessibilityLabel(String(localized: "Trim end"))
                        .accessibilityValue(VideoFormat.duration(end))
                        .accessibilityAdjustableAction { direction in
                            setEnd(end + (direction == .increment ? Self.accessibilityStep : -Self.accessibilityStep))
                        }
                }
                .frame(width: geo.size.width, alignment: .leading)
                .onAppear { onThumbnailCountChange(thumbnailCount(track: track)) }
                .onChange(of: thumbnailCount(track: track)) { _, count in onThumbnailCountChange(count) }
            }
            .frame(height: Self.barHeight)

            HStack {
                Text(VideoFormat.duration(start))
                Spacer()
                Text(VideoFormat.duration(end - start))
                    .foregroundStyle(.appForeground)
                    .fontWeight(.semibold)
                Spacer()
                Text(VideoFormat.duration(end))
            }
            .font(.system(.caption, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.appTextSecondary)
        }
    }

    private var safeDuration: Double { max(duration, 0.001) }

    private func playheadX(track: CGFloat) -> CGFloat {
        CGFloat(min(max(start, playhead), end) / safeDuration) * track
    }

    private var minimumLength: Double { min(Self.minimumLength, duration) }

    /// As many frames as fit the strip at the video's own shape.
    private func thumbnailCount(track: CGFloat) -> Int {
        let frameWidth = Self.barHeight * max(0.1, aspectRatio)
        return max(1, Int((track / frameWidth).rounded(.up)))
    }

    private func filmstrip(track: CGFloat) -> some View {
        HStack(spacing: 0) {
            if thumbnails.isEmpty {
                Color.appCard
            } else {
                ForEach(thumbnails.indices, id: \.self) { index in
                    ZStack {
                        Color.appCard
                        if let image = thumbnails[index] {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .transition(.opacity)
                        }
                    }
                    .frame(width: track / CGFloat(thumbnails.count), height: Self.barHeight)
                    .clipped()
                    .animation(Self.thumbnailFade, value: thumbnails[index] != nil)
                }
            }
        }
    }

    private func handle(systemImage: String, leading: Bool) -> some View {
        let radius = Self.cornerRadius
        return Image(systemName: systemImage)
            .font(.system(.body, weight: .bold))
            .foregroundStyle(.appOnKeep)
            .frame(width: Self.handleWidth, height: Self.barHeight)
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: leading ? radius : 0,
                    bottomLeadingRadius: leading ? radius : 0,
                    bottomTrailingRadius: leading ? 0 : radius,
                    topTrailingRadius: leading ? 0 : radius,
                    style: .continuous
                )
                .fill(Color.appKeep)
            )
            .contentShape(Rectangle().inset(by: -Self.handleHitOutset))
    }

    private func drag(
        origin: Binding<Double?>,
        current: Double,
        track: CGFloat,
        apply: @escaping (Double) -> Void
    ) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let base = origin.wrappedValue ?? current
                if origin.wrappedValue == nil { origin.wrappedValue = base }
                apply(base + Double(value.translation.width / track) * safeDuration)
            }
            .onEnded { _ in origin.wrappedValue = nil }
    }

    private func setStart(_ value: Double) {
        let limit = max(0, end - minimumLength)
        let wasAtLimit = start <= 0 || start >= limit
        start = min(max(0, value), limit)
        bumpIfNewlyAtLimit(was: wasAtLimit, now: start <= 0 || start >= limit)
        onScrub(start)
    }

    private func setEnd(_ value: Double) {
        let limit = min(duration, start + minimumLength)
        let wasAtLimit = end >= duration || end <= limit
        end = max(min(duration, value), limit)
        bumpIfNewlyAtLimit(was: wasAtLimit, now: end >= duration || end <= limit)
        onScrub(end)
    }

    /// One light bump when a handle reaches an end or the shortest length,
    /// not one per drag event while it stays there.
    private func bumpIfNewlyAtLimit(was: Bool, now: Bool) {
        if now, !was { HapticManager.shared.playNavigate() }
    }
}
