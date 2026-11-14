import SwiftUI
import Photos

struct SessionSummaryView: View {
    let group: PhotoGroup?
    let nextGroup: PhotoGroup?
    let outcome: DeletionOutcome?
    let deletedBytes: Int64
    var onDismiss: (() -> Void)? = nil
    var onContinue: (() -> Void)? = nil
    var onRetry: (() -> Void)? = nil
    var overrideDeletedCount: Int? = nil
    var continueLabel: String = "Done"
    var paintsBackground: Bool = true
    var statsFontSize: CGFloat = 56

    @Environment(\.dismiss) private var dismiss

    private func doDissmiss() { onDismiss != nil ? onDismiss!() : dismiss() }
    @State private var animatedCount: Int = 0
    @State private var animatedBytes: Int64 = 0
    @State private var totalBytes: Int64 = 0
    @State private var headline: String = ""
    @State private var nextThumbnails: [UIImage] = []
    @State private var countdown: Int = 5
    @State private var autoTask: Task<Void, Never>?
    @State private var burstStart: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var deletedCount: Int { overrideDeletedCount ?? group?.deletedAssets.count ?? 0 }
    private var isCancelledOrFailed: Bool {
        if case .cancelledByUser = outcome { return true }
        if case .failed = outcome { return true }
        return false
    }

    private static let savedHeadlines: [String] = [
        "Cleaned up.",
        "Space restored.",
        "Bytes back.",
        "Lighter library.",
        "Goodbye, doubles.",
        "Less is more.",
        "Curated, not hoarded.",
        "Future you waves.",
        "Done and dusted.",
        "On a roll.",
    ]

    private static let keptAllHeadlines: [String] = [
        "All keepers.",
        "Every shot stays.",
        "Good eye.",
    ]

    var body: some View {
        ZStack {
            if paintsBackground {
                GlassBackdrop()
            }
            VStack(spacing: 28) {
                if isCancelledOrFailed {
                    cancelledOrFailedContent
                } else {
                    committedContent
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 32)
            .padding(.bottom, 32)

        }
        .task {
            await loadNextThumbnails()
            // Run the count-up on initial appear when outcome is already
            // committed / nothing-to-delete (normal completion path).
            if !isCancelledOrFailed {
                await runCommittedAnimation()
            }
        }
        .onDisappear { autoTask?.cancel() }
        .onChange(of: outcome) { _, newOutcome in
            guard newOutcome == .committed || newOutcome == .nothingToDelete else { return }
            Task { await runCommittedAnimation() }
        }
        // Tick on each integer increment during the count-up animation
        .onChange(of: animatedCount) { _, newCount in
            guard newCount > 0 else { return }
            HapticManager.shared.playTick()
        }
        // Tick on each countdown decrement (4 → 3 → 2 → 1)
        .onChange(of: countdown) { _, newVal in
            guard newVal < 5 else { return }
            HapticManager.shared.playTick()
        }
    }

    private func runCommittedAnimation() async {
        let pool = deletedCount > 0 ? Self.savedHeadlines : Self.keptAllHeadlines
        headline = pool.randomElement() ?? "Done."
        totalBytes = deletedBytes
        animatedCount = 0
        animatedBytes = 0
        let now = Date.now
        if totalBytes > 0 && !reduceMotion {
            // The number climbs exactly as fast as the particles land:
            // it starts when the first one arrives and follows the same curve.
            burstStart = now
            await tickUp(
                count: deletedCount,
                bytes: totalBytes,
                from: now.addingTimeInterval(SavedBytesBurst.Timing.leadIn),
                duration: SavedBytesBurst.Timing.arrivalWindow
            )
            try? await Task.sleep(for: .seconds(SavedBytesBurst.Timing.linger))
            burstStart = nil
        } else {
            await tickUp(count: deletedCount, bytes: totalBytes, from: now, duration: Self.plainCountUpDuration)
        }
        if nextGroup != nil { startCountdown() }
    }

    private func startCountdown() {
        autoTask?.cancel()
        countdown = 5
        autoTask = Task {
            for i in stride(from: 5, through: 1, by: -1) {
                countdown = i
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
            }
            guard !Task.isCancelled else { return }
            doDissmiss()
            onContinue?()
        }
    }

    // MARK: - Committed (success / nothing-to-delete)

    @ViewBuilder
    private var committedContent: some View {
        Text(headline)
            .scaledFont(size: 30, weight: .bold, design: .rounded)
            .foregroundStyle(.appForeground)
            .multilineTextAlignment(.center)

        statsRow

        if deletedCount == 0 {
            Text("All photos kept this round.")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.appTextSecondary)
        }

        actionStack
    }

    private var statsRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            VStack(alignment: .center, spacing: 6) {
                Text("\(animatedCount)")
                    .scaledFont(size: statsFontSize, weight: .black, design: .rounded)
                    .foregroundStyle(.appDelete)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                Text(deletedCount == 1 ? "photo deleted" : "photos deleted")
                    .font(.system(.footnote, design: .rounded, weight: .medium))
                    .foregroundStyle(.appTextSecondary)
            }
            .frame(maxWidth: .infinity)

            Rectangle()
                .fill(Color.appForeground.opacity(0.1))
                .frame(width: 1, height: statsFontSize)
                .padding(.horizontal, 20)
                .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] }

            VStack(alignment: .center, spacing: 6) {
                Text(totalBytes > 0 ? animatedBytesString : "—")
                    .scaledFont(size: statsFontSize, weight: .black, design: .rounded)
                    .foregroundStyle(.appAccent)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                    .overlay {
                        if let burstStart {
                            SavedBytesBurst(start: burstStart)
                                .frame(width: SavedBytesBurst.side, height: SavedBytesBurst.side)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                Text("space saved")
                    .font(.system(.footnote, design: .rounded, weight: .medium))
                    .foregroundStyle(.appTextSecondary)
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var actionStack: some View {
        VStack(spacing: 10) {
            if let next = nextGroup {
                // UP NEXT card + Continue merged into one tappable block
                Button {
                    HapticManager.shared.playNavigate()
                    autoTask?.cancel()
                    doDissmiss()
                    onContinue?()
                } label: {
                    nextBatchCard(next: next, countdown: countdown)
                }
                .accessibilityIdentifier("continueSiftingButton")
            } else {
                Button {
                    HapticManager.shared.playNavigate()
                    doDissmiss()
                    onContinue?()
                } label: {
                    Text(continueLabel)
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .foregroundStyle(.appOnKeep)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(
                            LinearGradient(
                                colors: [.appKeepFill, .appKeepDeep],
                                startPoint: .leading, endPoint: .trailing
                            ),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                }
                .accessibilityIdentifier("continueSiftingButton")
            }

            if deletedCount > 0 {
                Button {
                    HapticManager.shared.playNavigate()
                    openRecentlyDeleted()
                } label: {
                    VStack(spacing: 4) {
                        Label("Open Photos", systemImage: "photo.on.rectangle")
                            .scaledFont(size: 14, weight: .medium, design: .rounded)
                        Text("Deleted photos stay 30 days in Collections → Utilities → Recently Deleted.")
                            .font(.system(.caption, design: .rounded))
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("viewRecentlyDeletedButton")
                    .foregroundStyle(.appTextSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            }
        }
    }

    @ViewBuilder
    private func nextBatchCard(next: PhotoGroup, countdown: Int? = nil) -> some View {
        VStack(spacing: 0) {
            // 2x2 thumbnail grid fills most of the card
            GeometryReader { geo in
                let cell = geo.size.width / 2
                LazyVGrid(columns: [GridItem(.fixed(cell), spacing: 2), GridItem(.fixed(cell), spacing: 2)], spacing: 2) {
                    ForEach(0..<min(4, next.assets.count), id: \.self) { i in
                        Group {
                            if i < nextThumbnails.count {
                                Image(uiImage: nextThumbnails[i])
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: cell, height: cell)
                                    .clipped()
                            } else {
                                Color.appForeground.opacity(0.06)
                                    .frame(width: cell, height: cell)
                            }
                        }
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            // Metadata + Continue inside the card
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    Rectangle().fill(Color.appForeground.opacity(0.12)).frame(height: 1)
                    Text("UP NEXT")
                        .font(.system(.caption2, design: .rounded, weight: .heavy))
                        .tracking(2)
                        .foregroundStyle(.appTextSecondary)
                    Rectangle().fill(Color.appForeground.opacity(0.12)).frame(height: 1)
                }

                VStack(spacing: 2) {
                    Text("\(next.assets.count) photos")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(.appForeground)
                    if let date = next.captureDate {
                        Text(date, format: .dateTime.month(.abbreviated).day().year())
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(.appTextSecondary)
                    }
                }

                Text(countdown.map { "Continue · \($0)" } ?? "Continue")
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .foregroundStyle(.appOnKeep)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .contentTransition(.numericText())
                    .animation(.default, value: countdown)
                    .background(
                        LinearGradient(
                            colors: [.appKeepFill, .appKeepDeep],
                            startPoint: .leading, endPoint: .trailing
                        ),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity)
        .appGlassPanel(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Cancelled / failed branch

    @ViewBuilder
    private var cancelledOrFailedContent: some View {
        Spacer(minLength: 0)

        Image(systemName: "exclamationmark.triangle.fill")
            .scaledFont(size: 44)
            .foregroundStyle(Color(hex: "FFB84D"))

        Text(cancelledTitle)
            .font(.system(.title, design: .rounded, weight: .bold))
            .foregroundStyle(.appForeground)
            .multilineTextAlignment(.center)

        Text(cancelledSubtitle)
            .font(.system(.subheadline, design: .rounded))
            .foregroundStyle(.appTextSecondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)

        Spacer(minLength: 16)

        VStack(spacing: 10) {
            Button {
                onRetry?()
            } label: {
                Text("Try Again")
                    .font(.system(.body, design: .rounded, weight: .semibold))
                    .foregroundStyle(.appOnKeep)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(
                        LinearGradient(
                            colors: [.appKeepFill, .appKeepDeep],
                            startPoint: .leading, endPoint: .trailing
                        ),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
            }

            if let next = nextGroup {
                Button {
                    doDissmiss()
                    onContinue?()
                } label: {
                    nextBatchCard(next: next)
                }
            } else {
                Button {
                    doDissmiss()
                    onContinue?()
                } label: {
                    Text(continueLabel)
                        .scaledFont(size: 14, weight: .medium, design: .rounded)
                        .foregroundStyle(.appTextSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
            }
        }
    }

    private var cancelledTitle: String {
        if case .cancelledByUser = outcome { return "Nothing was deleted" }
        return "Couldn't delete photos"
    }

    private var cancelledSubtitle: String {
        switch outcome {
        case .cancelledByUser:
            return "You dismissed the deletion request. Your swipe decisions are saved — try again whenever you're ready."
        case .failed(let reason):
            return reason
        default:
            return ""
        }
    }

    // MARK: - Helpers

    private var animatedBytesString: String {
        if animatedBytes >= 1_000_000_000 {
            return String(format: "%.0f GB", Double(animatedBytes) / 1_000_000_000)
        } else if animatedBytes >= 1_000_000 {
            return String(format: "%.0f MB", Double(animatedBytes) / 1_000_000)
        } else {
            return Self.numericByteFormatter.string(fromByteCount: animatedBytes)
        }
    }

    /// Below 1 MB only: digits in KB, so the count-up reads "0 KB", "98 KB",
    /// never "Zero KB" or "0 bytes".
    private static let numericByteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = .useKB
        f.allowsNonnumericFormatting = false
        return f
    }()

    private func loadNextThumbnails() async {
        guard let next = nextGroup else { return }
        let size = CGSize(width: 320, height: 320)
        for asset in next.assets.prefix(4) {
            if let img = await PhotoLibraryService.shared.loadThumbnail(for: asset, size: size) {
                nextThumbnails.append(img)
            }
        }
    }

    private static let plainCountUpDuration: TimeInterval = 1.0
    private static let countUpFrame: Duration = .milliseconds(16)

    /// Reads the wall clock each step instead of summing sleeps, so the
    /// count stays in sync with `SavedBytesBurst`'s TimelineView.
    private func tickUp(count target: Int, bytes targetBytes: Int64, from start: Date, duration: TimeInterval) async {
        let wait = start.timeIntervalSinceNow
        if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        while !Task.isCancelled {
            let t = min(1, max(0, Date.now.timeIntervalSince(start) / duration))
            let eased = SavedBytesBurst.arrivalCurve(t)
            animatedCount = Int((Double(target) * eased).rounded())
            animatedBytes = Int64((Double(targetBytes) * eased).rounded())
            if t >= 1 { break }
            try? await Task.sleep(for: Self.countUpFrame)
        }
        animatedCount = target
        animatedBytes = targetBytes
    }

    private func openRecentlyDeleted() {
        guard let url = URL(string: Self.photosAppURL) else { return }
        UIApplication.shared.open(url)
    }

    /// Opens the Photos app. iOS has no public link to the Recently Deleted
    /// album, so the button label tells the user where to find it.
    private static let photosAppURL = "photos-redirect://"
}

/// Tiny glowing specks appear in a tight ring around the "space saved"
/// number, drift, then get sucked in faster and faster, curling as they go.
/// A soft glow builds on the number as they land. One Canvas draw per frame;
/// particles are static data, so no per-particle state.
private struct SavedBytesBurst: View {
    static let side: CGFloat = 400

    /// Shared with `SessionSummaryView.tickUp`: the count-up starts at
    /// `leadIn` (first landing) and runs for `arrivalWindow` on `arrivalCurve`,
    /// which is also the curve the landing times are spread on.
    enum Timing {
        static let travel: Double = 0.42
        static let travelJitter: Double = 0.1
        static let leadIn: Double = travel + travelJitter
        static let arrivalWindow: Double = 0.32
        static let linger: Double = 0.18
        static var total: Double { leadIn + arrivalWindow + linger }
    }

    static func arrivalCurve(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    private static func inverseArrivalCurve(_ u: Double) -> Double { 1 - pow(1 - u, 1.0 / 3) }

    private enum Look {
        static let count = 150
        static let innerRadius: CGFloat = 44
        static let radiusSpread: CGFloat = 70
        static let xStretch: CGFloat = 1.5
        /// Higher = longer slow drift before the plunge.
        static let pull: Double = 2.6
        static let minSweep: Double = 0.25 * .pi
        static let sweepSpread: Double = 0.7 * .pi
        static let minSize: CGFloat = 0.5
        static let sizeSpread: CGFloat = 1.0
        static let trail: Double = 0.06
        static let trailSamples = 3
        static let glowScale: CGFloat = 3.4
        static let glowAlpha: Double = 0.28
        static let cyanShare: Double = 0.25
        static let sparkDuration: Double = 0.1
        static let landingSpreadX: Double = 90
        static let landingSpreadY: Double = 18
        static let coreGlowRadius: CGFloat = 80
        static let coreGlowAlpha: Double = 0.4
        static let coreGlowSquash: CGFloat = 0.5
    }

    private struct Particle {
        let startAngle: Double
        let sweep: Double
        let radius: CGFloat
        let travel: Double
        let delay: Double
        let size: CGFloat
        let isCyan: Bool
        let landing: CGVector
        var arrival: Double { delay + travel }
    }

    let start: Date

    private static let particles: [Particle] = (0..<Look.count).map { i in
        var rng = SplitMix(seed: UInt64(i + 1) &* 0x9E37_79B9_7F4A_7C15)
        let share = (Double(i) + rng.unit()) / Double(Look.count)
        let arrival = Timing.leadIn + Timing.arrivalWindow * inverseArrivalCurve(share)
        let travel = Timing.travel + (rng.unit() * 2 - 1) * Timing.travelJitter
        return Particle(
            startAngle: rng.unit() * 2 * .pi,
            sweep: Look.minSweep + rng.unit() * Look.sweepSpread,
            radius: Look.innerRadius + CGFloat(rng.unit()) * Look.radiusSpread,
            travel: travel,
            delay: arrival - travel,
            size: Look.minSize + CGFloat(rng.unit()) * Look.sizeSpread,
            isCyan: rng.unit() < Look.cyanShare,
            landing: CGVector(dx: (rng.unit() - 0.5) * Look.landingSpreadX, dy: (rng.unit() - 0.5) * Look.landingSpreadY)
        )
    }

    var body: some View {
        TimelineView(.animation) { context in
            let elapsed = context.date.timeIntervalSince(start)
            Canvas { canvas, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                drawCoreGlow(in: canvas, center: center, elapsed: elapsed)
                for p in Self.particles {
                    let shading = GraphicsContext.Shading.color(p.isCyan ? .appKeep : .appAccent)
                    let t = (elapsed - p.delay) / p.travel
                    if t >= 1 {
                        let k = (elapsed - p.arrival) / Look.sparkDuration
                        guard k < 1 else { continue }
                        let target = Self.target(of: p, center: center)
                        let r = p.size * (1 + 1.5 * CGFloat(k))
                        canvas.opacity = (1 - k) * 0.8
                        canvas.fill(Self.dot(at: target, radius: r), with: shading)
                        continue
                    }
                    guard t >= 0 else { continue }

                    let head = Self.position(of: p, at: t, center: center)
                    let alpha = min(1, t * 5) * (0.5 + 0.5 * t)
                    let core = p.size * (1 - 0.35 * CGFloat(pow(t, 4)))

                    canvas.opacity = alpha * Look.glowAlpha
                    canvas.fill(Self.dot(at: head, radius: core * Look.glowScale), with: shading)

                    var streak = Path()
                    let tail = max(0, t - Look.trail)
                    for s in 0...Look.trailSamples {
                        let st = tail + (t - tail) * Double(s) / Double(Look.trailSamples)
                        let point = Self.position(of: p, at: st, center: center)
                        if s == 0 { streak.move(to: point) } else { streak.addLine(to: point) }
                    }
                    canvas.opacity = alpha * 0.7
                    canvas.stroke(streak, with: shading, style: StrokeStyle(lineWidth: core * 1.2, lineCap: .round))

                    canvas.opacity = alpha
                    canvas.fill(Self.dot(at: head, radius: core), with: shading)
                }
            }
            .opacity(elapsed > Timing.total ? 0 : 1)
        }
    }

    /// Grows with the share of specks that have landed, then fades in `linger`.
    private func drawCoreGlow(in canvas: GraphicsContext, center: CGPoint, elapsed: Double) {
        let landed = Self.arrivalCurve(min(1, max(0, (elapsed - Timing.leadIn) / Timing.arrivalWindow)))
        let fadeOut = 1 - min(1, max(0, (elapsed - Timing.leadIn - Timing.arrivalWindow) / Timing.linger))
        let strength = landed * fadeOut
        guard strength > 0 else { return }
        let r = Look.coreGlowRadius * CGFloat(0.6 + 0.4 * landed)
        var glow = canvas
        glow.opacity = strength * Look.coreGlowAlpha
        glow.translateBy(x: center.x, y: center.y)
        glow.scaleBy(x: Look.xStretch, y: Look.coreGlowSquash)
        glow.fill(
            Self.dot(at: .zero, radius: r),
            with: .radialGradient(
                Gradient(colors: [.appAccent, .appAccent.opacity(0)]),
                center: .zero, startRadius: 0, endRadius: r
            )
        )
    }

    private static func dot(at point: CGPoint, radius r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
    }

    private static func target(of p: Particle, center: CGPoint) -> CGPoint {
        CGPoint(x: center.x + p.landing.dx, y: center.y + p.landing.dy)
    }

    /// The distance shrinks as 1 - t^pull: a slow drift, then a fast plunge.
    /// The angle turns as t³, so each speck curls hardest at the end, like
    /// something caught in a drain. All specks turn the same way.
    private static func position(of p: Particle, at t: Double, center: CGPoint) -> CGPoint {
        let target = target(of: p, center: center)
        let fall = CGFloat(1 - pow(t, Look.pull))
        let angle = p.startAngle - p.sweep * pow(t, 3)
        return CGPoint(
            x: target.x + CGFloat(cos(angle)) * p.radius * Look.xStretch * fall,
            y: target.y + CGFloat(sin(angle)) * p.radius * fall
        )
    }
}

private struct SplitMix {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}

