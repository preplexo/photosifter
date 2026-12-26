import Foundation

/// One short clip of the current video, encoded with the chosen settings.
struct QualitySampleRequest: Equatable, Sendable {
    static let length = 10.0

    let itemID: String
    /// The user's settings with the trim narrowed to the sample window.
    let settings: VideoCompressionSettings

    var start: Double { settings.trimStart }

    /// The sample to show for these settings, starting at `anchor` (the point
    /// the user last picked). nil when the copy would look like the original.
    static func make(
        itemID: String,
        source: VideoSource,
        settings: VideoCompressionSettings,
        anchor: Double
    ) -> QualitySampleRequest? {
        let plan = VideoCompressionPlan(source: source, settings: settings)
        let lowersQuality = settings.quality.effective(for: source) != .original
        guard plan.lowersResolution || plan.lowersFrameRate || lowersQuality else { return nil }
        let start = max(plan.trimStart, min(anchor, plan.trimStart + plan.duration - length))
        var sampled = settings
        sampled.trimStart = start
        sampled.trimEnd = min(start + length, plan.trimStart + plan.duration)
        guard VideoCompressionPlan(source: source, settings: sampled).duration > 0 else { return nil }
        return QualitySampleRequest(itemID: itemID, settings: sampled)
    }
}

/// Runs at most one sample encode. A new request waits `delay` so a drag does
/// not start an encode per frame, and cancels the encode it replaces. A
/// result that is no longer the wanted request is handed to `discard`.
@MainActor
final class QualitySampleScheduler<Output> {
    typealias Encode = @MainActor (QualitySampleRequest) async -> Output?

    nonisolated static var defaultDelay: Duration { .milliseconds(250) }

    private let delay: Duration
    private let encode: Encode
    private var task: Task<Void, Never>?
    private(set) var pending: QualitySampleRequest?

    var onReady: (QualitySampleRequest, Output) -> Void = { _, _ in }
    var discard: (Output) -> Void = { _ in }

    init(delay: Duration = defaultDelay, encode: @escaping Encode) {
        self.delay = delay
        self.encode = encode
    }

    var isPending: Bool { pending != nil }

    /// Asks for `request`; nil stops any pending work.
    func request(_ request: QualitySampleRequest?) {
        guard request != pending else { return }
        task?.cancel()
        task = nil
        pending = request
        guard let request else { return }
        let delay = delay
        task = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            let output = await self.encode(request)
            guard let output else {
                if !Task.isCancelled, self.pending == request { self.pending = nil }
                return
            }
            guard !Task.isCancelled, self.pending == request else {
                self.discard(output)
                return
            }
            self.pending = nil
            self.task = nil
            self.onReady(request, output)
        }
    }

    func cancel() {
        request(nil)
    }
}
