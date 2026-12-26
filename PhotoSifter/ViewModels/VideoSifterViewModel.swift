import AVFoundation
import Observation
import Photos
import UIKit

enum VideoCompressionFailure: Hashable {
    case unavailable
    case notEnoughSpace
    case encodeFailed
    case notSmaller
    case saveFailed

    var message: String {
        switch self {
        case .unavailable:
            String(localized: "A video is not on this iPhone. It may be stored in iCloud.")
        case .notEnoughSpace:
            String(localized: "Not enough free space to make the smaller copy.")
        case .encodeFailed:
            String(localized: "A video could not be compressed.")
        case .notSmaller:
            String(localized: "A result was not smaller than the original, so it was not replaced.")
        case .saveFailed:
            String(localized: "A smaller copy could not be saved to Photos.")
        }
    }

    /// The reason when several videos failed the same way; nil when the
    /// count alone says it.
    var pluralReason: String? {
        switch self {
        case .unavailable:
            String(localized: "They are not on this iPhone. They may be stored in iCloud.")
        case .notEnoughSpace:
            String(localized: "There is not enough free space to make the smaller copies.")
        case .encodeFailed:
            nil
        case .notSmaller:
            String(localized: "The results were not smaller than the originals, so nothing was replaced.")
        case .saveFailed:
            String(localized: "The smaller copies could not be saved to Photos.")
        }
    }

    /// "3 videos could not be compressed." plus the shared reason, if any.
    static func summary(count: Int, reasons: Set<VideoCompressionFailure>) -> String? {
        guard count > 0 else { return nil }
        if count == 1, let only = reasons.first, reasons.count == 1 { return only.message }
        let headline = String.inflected("^[\(count) video](inflect: true) could not be compressed.")
        guard reasons.count == 1, let reason = reasons.first?.pluralReason else { return headline }
        return headline + " " + reason
    }
}

/// The Videos queue: every video in the library, biggest first, flicked like
/// photos. Right keeps, left compresses with the chosen caps and trim, and the
/// delete button marks for delete. Picking compress starts the encode into a
/// temp file right away, one video at a time. Nothing touches Photos until
/// `apply()`.
@Observable
@MainActor
final class VideoSifterViewModel {
    struct ApplyProgress: Equatable {
        enum Phase: Equatable {
            case encoding
            case saving
        }

        var index: Int
        var total: Int
        var fraction: Double
        var phase: Phase = .encoding
        /// iOS stopped an encode while FlickPic was in the background. It
        /// starts again when the app is back.
        var isPaused = false

        /// One bar for the whole batch: finished videos plus the share of the
        /// one being encoded.
        static func overall(states: [EncodeState?], activeFraction: Double) -> ApplyProgress {
            let total = states.count
            guard total > 0 else { return ApplyProgress(index: 0, total: 0, fraction: 1) }
            let done = states.filter { $0?.isFinished ?? true }.count
            let encoding = states.contains { $0 == .encoding }
            let current = encoding ? min(1, max(0, activeFraction)) : 0
            return ApplyProgress(
                index: min(total, done + 1),
                total: total,
                fraction: min(1, (Double(done) + current) / Double(total)),
                isPaused: states.contains { $0 == .interrupted }
            )
        }
    }

    struct EncodedVideo: Equatable {
        let url: URL
        let bytes: Int64
        let duration: Double
    }

    enum EncodeState: Equatable {
        case waiting
        case encoding
        /// iOS took the encoder away in the background. Runs again on return.
        case interrupted
        case ready(EncodedVideo)
        case failed(VideoCompressionFailure)

        var isFinished: Bool {
            switch self {
            case .waiting, .encoding, .interrupted: false
            case .ready, .failed: true
            }
        }
    }

    struct ApplyResult: Equatable {
        var compressedCount = 0
        var deletedCount = 0
        var keptCount = 0
        var savedBytes: Int64 = 0
        var failure: VideoCompressionFailure?
        var failureReasons: Set<VideoCompressionFailure> = []
        var failedCount = 0
        /// Copies are saved but the user said no to the delete prompt.
        var deleteDeclined = false

        mutating func recordFailure(_ reason: VideoCompressionFailure) {
            failure = failure ?? reason
            failureReasons.insert(reason)
            failedCount += 1
        }

        var failureSummary: String? {
            VideoCompressionFailure.summary(count: failedCount, reasons: failureReasons)
        }
    }

    enum QualitySampleState: Equatable {
        case none
        case preparing
        case showing
    }

    static let maxThumbnailCount = 16
    private static let thumbnailMaxSide: CGFloat = 160
    private static let freeSpaceMargin = 1.2
    private static let timescale: CMTimeScale = 600
    private static let playheadInterval = 0.05
    private static let applyPollInterval = Duration.milliseconds(100)

    private(set) var queue: [VideoItem] = []
    private(set) var isLoading = true
    private(set) var currentIndex = 0
    private(set) var decisions: [String: VideoDecision] = [:]

    private(set) var source: VideoSource?
    private(set) var thumbnails: [UIImage?] = []
    private(set) var player: AVPlayer?
    private(set) var isCurrentUnavailable = false
    private(set) var isPlaying = false
    private(set) var isMuted = false
    private(set) var playhead: Double = 0
    private(set) var isFullScreenPresented = false

    private(set) var applyProgress: ApplyProgress?
    var lastResult: ApplyResult?

    private(set) var sessionSavedBytes: Int64 = 0
    private(set) var sessionResolvedCount = 0

    private var settingsByID: [String: VideoCompressionSettings] = [:]
    private var skippedIDs: Set<String> = []
    private var actionHistory: [(id: String, decision: VideoDecision?)] = []
    private var readyCopies: [String: VideoCopy] = [:]
    private var copyBytes: [String: Int64] = [:]
    private var timeObserver: Any?
    private var rateObservation: NSKeyValueObservation?
    private var seekChaser: PlayerSeekChaser?
    private var currentAsset: AVAsset?
    private var previewTask: Task<Void, Never>?
    private var thumbnailTask: Task<Void, Never>?
    private var thumbnailCount = 0
    private(set) var qualitySample: QualitySampleState = .none
    private var mainItem: AVPlayerItem?
    @ObservationIgnored private lazy var sampleScheduler = makeSampleScheduler()
    private var shownSample: QualitySampleRequest?
    private var sampleAnchor = 0.0
    private var sampleURL: URL?
    private var sampleStart = 0.0
    private var sampleDuration = 0.0
    private(set) var encodeStates: [String: EncodeState] = [:]
    private(set) var encodeFraction: Double = 0
    private var activeEncodeID: String?
    private var activeTranscoder: VideoTranscoder?
    private var encodeWorker: Task<Void, Never>?
    private var backgroundWork: VideoBackgroundWork?
    private var encodesPaused = false
    private var isAppInBackground = false
    private var backgroundEpoch = 0
    private var applyCancelled = false
    @ObservationIgnored private var lifecycleTasks: [Task<Void, Never>] = []

    private let replacer: VideoReplacer
    private let keptStore: VideoKeptStore

    init(
        library: any VideoLibraryReplacing = VideoLibraryService.shared,
        keptStore: VideoKeptStore = .shared
    ) {
        self.replacer = VideoReplacer(library: library)
        self.keptStore = keptStore
        observeAppLifecycle()
    }

    // MARK: - Queue

    func load() async {
        guard isLoading else { return }
        VideoTranscoder.clearWorkDirectory()
        let kept = await keptStore.all()
        queue = await VideoLibraryService.shared.fetchVideos(excluding: kept)
        isLoading = false
    }

    var currentItem: VideoItem? {
        queue.indices.contains(currentIndex) ? queue[currentIndex] : nil
    }

    var nextItem: VideoItem? {
        queue.indices.contains(currentIndex + 1) ? queue[currentIndex + 1] : nil
    }

    var isQueueExhausted: Bool { currentIndex >= queue.count }
    var hasPendingDecisions: Bool { !decisions.isEmpty }
    var canUndo: Bool { !actionHistory.isEmpty }
    var canSkip: Bool { currentItem.map { !skippedIDs.contains($0.id) } ?? false }
    var isApplying: Bool { applyProgress != nil }

    func pendingCount(_ decision: VideoDecision) -> Int {
        decisions.values.reduce(0) { $0 + ($1 == decision ? 1 : 0) }
    }

    // MARK: - Settings and plan

    var settings: VideoCompressionSettings {
        get {
            guard let item = currentItem else { return VideoCompressionSettings(duration: 0) }
            return settingsByID[item.id] ?? defaultSettings(for: item)
        }
        set {
            guard let item = currentItem else { return }
            let old = settings
            guard old != newValue else { return }
            settingsByID[item.id] = newValue
            if old.resolution != newValue.resolution || old.frameRate != newValue.frameRate { refreshPreview() }
            if old.trimEnd != newValue.trimEnd { applyTrimToPlayer() }
            refreshQualitySample()
        }
    }

    var currentSource: VideoSource? { source ?? currentItem?.metadataSource }

    var plan: VideoCompressionPlan? {
        currentSource.map { VideoCompressionPlan(source: $0, settings: settings) }
    }

    var canCompress: Bool { !isCurrentUnavailable && (plan?.canCompress ?? false) }

    private func defaultSettings(for item: VideoItem) -> VideoCompressionSettings {
        let duration = item.id == currentItem?.id ? source?.duration ?? item.asset.duration : item.asset.duration
        return VideoCompressionSettings(duration: duration)
    }

    // MARK: - Decisions

    func keep() { record(.keep) }

    func compress() {
        guard canCompress, let item = currentItem else { return }
        settingsByID[item.id] = settings
        record(.compress)
        startEncode(for: item.id)
    }

    func delete() { record(.delete) }

    private func record(_ decision: VideoDecision) {
        guard let item = currentItem else { return }
        decisions[item.id] = decision
        actionHistory.append((item.id, decision))
        var next = currentIndex + 1
        while next < queue.count, decisions[queue[next].id] != nil { next += 1 }
        currentIndex = min(next, queue.count)
    }

    func skip() {
        guard let item = currentItem, !skippedIDs.contains(item.id) else { return }
        skippedIDs.insert(item.id)
        actionHistory.append((item.id, nil))
        var next = currentIndex + 1
        while next < queue.count, decisions[queue[next].id] != nil || skippedIDs.contains(queue[next].id) {
            next += 1
        }
        currentIndex = min(next, queue.count)
        HapticManager.shared.playNavigate()
        SoundManager.shared.playSkip()
    }

    func undo() {
        guard let last = actionHistory.popLast() else { return }
        if last.decision != nil {
            clearDecision(for: last.id)
        } else {
            skippedIDs.remove(last.id)
        }
        if let index = queue.firstIndex(where: { $0.id == last.id }) { currentIndex = index }
        HapticManager.shared.playUndo()
        SoundManager.shared.playUndo()
    }

    func jumpTo(assetID: String) {
        guard let index = queue.firstIndex(where: { $0.id == assetID }) else { return }
        if decisions[assetID] != nil {
            clearDecision(for: assetID)
            actionHistory.removeAll { $0.id == assetID }
        }
        currentIndex = index
    }

    private func clearDecision(for id: String) {
        decisions[id] = nil
        readyCopies[id] = nil
        copyBytes[id] = nil
        cancelEncode(for: id)
    }

    // MARK: - Background encode

    private func startEncode(for id: String) {
        guard readyCopies[id] == nil else { return }
        encodeStates[id] = .waiting
        startEncodeWorker()
    }

    private func startEncodeWorker() {
        guard encodeWorker == nil, !encodesPaused,
              encodeStates.values.contains(.waiting)
        else { return }
        backgroundWork = VideoBackgroundWork(
            title: String(localized: "Compressing videos"),
            subtitle: String(localized: "FlickPic is making smaller copies."),
        ) { [weak self] in self?.backgroundTimeEnded() }
        encodeWorker = Task { [weak self] in await self?.runEncodes() }
    }

    private func cancelEncode(for id: String) {
        if case .ready(let video) = encodeStates[id] {
            try? FileManager.default.removeItem(at: video.url)
        }
        if activeEncodeID == id { activeTranscoder?.cancel() }
        encodeStates[id] = nil
    }

    private func runEncodes() async {
        while !encodesPaused, let item = queue.first(where: { encodeStates[$0.id] == .waiting }) {
            activeEncodeID = item.id
            encodeStates[item.id] = .encoding
            encodeFraction = 0
            let outcome = await encode(item)
            activeEncodeID = nil
            if encodeStates[item.id] == .encoding {
                let retryNow = outcome == .interrupted && !isAppInBackground && !encodesPaused
                encodeStates[item.id] = retryNow ? .waiting : outcome
                if outcome == .interrupted, isAppInBackground { encodesPaused = true }
            } else if case .ready(let video) = outcome {
                try? FileManager.default.removeItem(at: video.url)
            }
        }
        encodeWorker = nil
        backgroundWork?.finish(success: !encodesPaused)
        backgroundWork = nil
    }

    private func encode(_ item: VideoItem) async -> EncodeState {
        let epoch = backgroundEpoch
        guard let asset = await VideoLibraryService.shared.loadAVAsset(for: item.asset),
              let source = try? await VideoTranscoder.loadSource(from: asset, fileBytes: item.fileBytes)
        else { return wasInterrupted(since: epoch, error: nil) ? .interrupted : .failed(.unavailable) }
        let settings = settingsByID[item.id] ?? defaultSettings(for: item)
        let plan = VideoCompressionPlan(source: source, settings: settings)

        if let free = VideoLibraryService.freeDiskBytes(),
           Double(free) < Double(plan.estimatedBytes) * Self.freeSpaceMargin {
            return .failed(.notEnoughSpace)
        }

        let transcoder = VideoTranscoder()
        activeTranscoder = transcoder
        defer { activeTranscoder = nil }
        let outputURL = VideoTranscoder.makeOutputURL()
        let id = item.id
        let capture = VideoCaptureInfo(date: item.asset.creationDate, coordinate: item.asset.location?.coordinate)

        do {
            try await transcoder.transcode(asset: asset, plan: plan, to: outputURL, capture: capture) { [weak self] value in
                Task { @MainActor in
                    guard let self, self.activeEncodeID == id else { return }
                    self.encodeFraction = value
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            return wasInterrupted(since: epoch, error: error) ? .interrupted : .failed(.encodeFailed)
        }
        guard await VideoTranscoder.isValidOutput(at: outputURL, expectedDuration: plan.duration) else {
            try? FileManager.default.removeItem(at: outputURL)
            return wasInterrupted(since: epoch, error: nil) ? .interrupted : .failed(.encodeFailed)
        }
        let newBytes = Self.fileBytes(at: outputURL)
        guard newBytes > 0, newBytes < item.fileBytes else {
            try? FileManager.default.removeItem(at: outputURL)
            return .failed(.notSmaller)
        }
        return .ready(EncodedVideo(url: outputURL, bytes: newBytes, duration: plan.duration))
    }

    /// An encode that broke because the app left the screen is paused, not failed.
    private func wasInterrupted(since epoch: Int, error: Error?) -> Bool {
        Self.isInterruption(
            error: error,
            wentToBackground: backgroundEpoch != epoch || isAppInBackground,
            backgroundTimeEnded: encodesPaused
        )
    }

    nonisolated static func isInterruption(error: Error?, wentToBackground: Bool, backgroundTimeEnded: Bool) -> Bool {
        if wentToBackground || backgroundTimeEnded { return true }
        guard let error = error as NSError? else { return false }
        return error.domain == AVFoundationErrorDomain && error.code == AVError.Code.operationInterrupted.rawValue
    }

    // MARK: - App lifecycle

    private func observeAppLifecycle() {
        let center = NotificationCenter.default
        lifecycleTasks = [
            Task { [weak self] in
                for await _ in center.notifications(named: UIApplication.didEnterBackgroundNotification) {
                    self?.appDidEnterBackground()
                }
            },
            Task { [weak self] in
                for await _ in center.notifications(named: UIApplication.willEnterForegroundNotification) {
                    self?.appWillEnterForeground()
                }
            },
        ]
    }

    private func appDidEnterBackground() {
        isAppInBackground = true
        backgroundEpoch += 1
        pause()
    }

    private func appWillEnterForeground() {
        isAppInBackground = false
        resumeInterruptedEncodes()
    }

    /// iOS ended the background time: stop the encode cleanly so it can run
    /// again from the start when the app is back. A half-written file cannot
    /// be picked up where it stopped.
    private func backgroundTimeEnded() {
        encodesPaused = true
        if let activeEncodeID { encodeStates[activeEncodeID] = .interrupted }
        activeTranscoder?.cancel()
    }

    func resumeInterruptedEncodes() {
        encodesPaused = false
        for (id, state) in encodeStates where state == .interrupted {
            encodeStates[id] = .waiting
        }
        startEncodeWorker()
        if isApplying { backgroundWork?.continueInBackground() }
    }

    // MARK: - Current video

    func loadCurrent() async {
        tearDownPlayer()
        source = nil
        thumbnails = []
        isCurrentUnavailable = false
        guard let item = currentItem else { return }
        guard let asset = await VideoLibraryService.shared.loadAVAsset(for: item.asset),
              let loaded = try? await VideoTranscoder.loadSource(from: asset, fileBytes: item.fileBytes)
        else {
            if currentItem?.id == item.id { isCurrentUnavailable = true }
            return
        }
        guard currentItem?.id == item.id, !Task.isCancelled else { return }
        source = loaded
        let newItem = AVPlayerItem(asset: asset)
        mainItem = newItem
        let newPlayer = AVPlayer(playerItem: newItem)
        newPlayer.isMuted = isMuted
        timeObserver = newPlayer.addPeriodicTimeObserver(
            forInterval: Self.time(Self.playheadInterval), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        rateObservation = newPlayer.observe(\.rate) { [weak self] observed, _ in
            let playing = observed.rate != 0
            Task { @MainActor in
                guard let self, self.player === observed, self.isPlaying != playing else { return }
                self.setPlaying(playing)
            }
        }
        player = newPlayer
        seekChaser = PlayerSeekChaser(player: newPlayer)
        currentAsset = asset
        sampleAnchor = settings.trimStart
        applyTrimToPlayer()
        refreshPreview()
        refreshQualitySample()
        loadThumbnails()
    }

    func togglePlayback() {
        guard let player else { return }
        if isPlaying {
            pause()
        } else if qualitySample == .showing {
            if playhead >= sampleStart + sampleDuration - Self.playheadInterval {
                player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            }
            player.play()
            setPlaying(true)
        } else {
            applyTrimToPlayer()
            if playhead >= settings.trimEnd - Self.playheadInterval || playhead < settings.trimStart {
                player.seek(to: Self.time(settings.trimStart), toleranceBefore: .zero, toleranceAfter: .zero)
            }
            player.play()
            setPlaying(true)
        }
    }

    func pause() {
        guard !isFullScreenPresented else { return }
        player?.pause()
        setPlaying(false)
    }

    func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
        VideoAudioSession.update(isPlaying: isPlaying, isMuted: isMuted)
    }

    private func setPlaying(_ playing: Bool) {
        isPlaying = playing
        VideoAudioSession.update(isPlaying: playing || isFullScreenPresented, isMuted: isMuted)
    }

    // MARK: - Full screen

    /// Full screen plays the whole video, not the short quality sample.
    func fullScreenWillPresent() {
        sampleScheduler.cancel()
        endQualitySample()
        isFullScreenPresented = true
        VideoAudioSession.beginMoviePlayback()
    }

    func fullScreenDidDismiss() {
        isFullScreenPresented = false
        if let player {
            isMuted = player.isMuted
            player.pause()
        }
        setPlaying(false)
        VideoAudioSession.restoreAmbient()
        refreshQualitySample()
    }

    /// Shows the frame at `seconds` and keeps playback inside the trimmed range.
    /// The quality sample is made again from this point once the finger rests.
    func scrub(to seconds: Double) {
        guard player != nil else { return }
        pause()
        if qualitySample == .showing { endQualitySample() }
        applyTrimToPlayer()
        playhead = seconds
        sampleAnchor = seconds
        seekChaser?.seek(to: Self.time(seconds))
        refreshQualitySample()
    }

    private func tick(_ seconds: Double) {
        guard isPlaying else { return }
        if qualitySample == .showing {
            playhead = sampleStart + seconds
            guard seconds >= sampleDuration - Self.playheadInterval, let player else { return }
            player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            player.play()
            return
        }
        playhead = seconds
        guard seconds >= settings.trimEnd - Self.playheadInterval, let player else { return }
        player.seek(to: Self.time(settings.trimStart), toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
    }

    /// Plays the video at the chosen size and frame rate, so the user sees
    /// what the smaller copy will look like before picking compress.
    private func refreshPreview() {
        previewTask?.cancel()
        guard let item = mainItem, let asset = currentAsset, let plan else { return }
        guard plan.lowersResolution || plan.lowersFrameRate else {
            item.videoComposition = nil
            return
        }
        let size = plan.outputSize
        let frameRate = plan.lowersFrameRate ? plan.frameRate : nil
        previewTask = Task { [weak self] in
            guard let composition = try? await Self.previewComposition(for: asset, size: size, frameRate: frameRate),
                  !Task.isCancelled, self?.mainItem === item
            else { return }
            item.videoComposition = composition
        }
    }

    private static func previewComposition(
        for asset: AVAsset, size: CGSize, frameRate: Double?
    ) async throws -> AVVideoComposition {
        let composition = try await AVMutableVideoComposition.videoComposition(with: asset) { request in
            let image = request.sourceImage
            let scale = request.renderSize.width / max(1, image.extent.width)
            request.finish(with: image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)), context: nil)
        }
        composition.renderSize = size
        if let frameRate {
            composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(frameRate.rounded()))
        }
        return composition
    }

    private func applyTrimToPlayer() {
        guard qualitySample != .showing else { return }
        mainItem?.forwardPlaybackEndTime = Self.time(settings.trimEnd)
    }

    // MARK: - Quality sample

    /// The sample the player should show for the current video, settings and point.
    var wantedQualitySample: QualitySampleRequest? {
        guard let item = currentItem, let source, player != nil, !isCurrentUnavailable else { return nil }
        return QualitySampleRequest.make(itemID: item.id, source: source, settings: settings, anchor: sampleAnchor)
    }

    /// Called on first show, on every setting change and on every new point.
    /// A sample made for other settings or another point is never shown.
    private func refreshQualitySample() {
        let wanted = wantedQualitySample
        if wanted != shownSample { endQualitySample() }
        sampleScheduler.request(wanted == shownSample ? nil : wanted)
        updateQualitySampleState()
    }

    private func updateQualitySampleState() {
        qualitySample = sampleScheduler.isPending ? .preparing : (shownSample != nil ? .showing : .none)
    }

    private func makeSampleScheduler() -> QualitySampleScheduler<URL> {
        let scheduler = QualitySampleScheduler<URL> { [weak self] request in
            await self?.encodeSample(request)
        }
        scheduler.onReady = { [weak self] request, url in self?.showSample(request, at: url) }
        scheduler.discard = { url in try? FileManager.default.removeItem(at: url) }
        return scheduler
    }

    private func encodeSample(_ request: QualitySampleRequest) async -> URL? {
        guard let asset = currentAsset, let source, currentItem?.id == request.itemID else { return nil }
        let plan = VideoCompressionPlan(source: source, settings: request.settings)
        let url = VideoTranscoder.makeOutputURL()
        do {
            try await VideoTranscoder().transcode(asset: asset, plan: plan, to: url) { _ in }
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    private func showSample(_ request: QualitySampleRequest, at url: URL) {
        guard request == wantedQualitySample, !isFullScreenPresented, let player, let source else {
            try? FileManager.default.removeItem(at: url)
            if !isFullScreenPresented { refreshQualitySample() }
            return
        }
        let plan = VideoCompressionPlan(source: source, settings: request.settings)
        let wasPlaying = isPlaying
        let offset = min(max(0, playhead - plan.trimStart), max(0, plan.duration - Self.playheadInterval))
        if let sampleURL { try? FileManager.default.removeItem(at: sampleURL) }
        sampleURL = url
        sampleStart = plan.trimStart
        sampleDuration = plan.duration
        shownSample = request
        seekChaser?.reset()
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
        if offset > 0 { player.seek(to: Self.time(offset), toleranceBefore: .zero, toleranceAfter: .zero) }
        playhead = plan.trimStart + offset
        qualitySample = .showing
        if wasPlaying { player.play() }
    }

    private func endQualitySample() {
        if shownSample != nil, let mainItem, let player {
            let wasPlaying = isPlaying
            player.pause()
            seekChaser?.reset()
            player.replaceCurrentItem(with: mainItem)
            mainItem.forwardPlaybackEndTime = Self.time(settings.trimEnd)
            seekChaser?.seek(to: Self.time(playhead))
            if wasPlaying, !isFullScreenPresented { setPlaying(false) }
        }
        if let sampleURL { try? FileManager.default.removeItem(at: sampleURL) }
        sampleURL = nil
        shownSample = nil
        updateQualitySampleState()
    }

    // MARK: - Thumbnails

    /// The trim bar asks for as many frames as fit its width at the video's shape.
    func setThumbnailCount(_ count: Int) {
        let clamped = min(max(1, count), Self.maxThumbnailCount)
        guard clamped != thumbnailCount else { return }
        thumbnailCount = clamped
        loadThumbnails()
    }

    private func loadThumbnails() {
        thumbnailTask?.cancel()
        guard let asset = currentAsset, let duration = source?.duration, let id = currentItem?.id,
              thumbnailCount > 0
        else { return }
        let count = thumbnailCount
        thumbnails = Array(repeating: nil, count: count)
        let times = (0..<count).map { Self.time(duration * (Double($0) + 0.5) / Double(count)) }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: Self.thumbnailMaxSide, height: Self.thumbnailMaxSide)
        thumbnailTask = Task { [weak self] in
            for await result in generator.images(for: times) {
                guard !Task.isCancelled, let self, self.currentItem?.id == id,
                      self.thumbnails.count == count
                else { return }
                guard let index = times.firstIndex(of: result.requestedTime),
                      let image = try? result.image
                else { continue }
                self.thumbnails[index] = UIImage(cgImage: image)
            }
        }
    }

    private func tearDownPlayer() {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        rateObservation?.invalidate()
        rateObservation = nil
        previewTask?.cancel()
        previewTask = nil
        thumbnailTask?.cancel()
        thumbnailTask = nil
        sampleScheduler.cancel()
        if let sampleURL { try? FileManager.default.removeItem(at: sampleURL) }
        sampleURL = nil
        shownSample = nil
        qualitySample = .none
        mainItem = nil
        currentAsset = nil
        seekChaser = nil
        player?.pause()
        player = nil
        setPlaying(false)
        playhead = 0
    }

    // MARK: - Apply

    /// Waits for the encodes still running, saves every smaller copy to
    /// Photos, then asks iOS once to delete the replaced originals and the
    /// videos marked for delete.
    func apply() async {
        guard !isApplying, hasPendingDecisions else { return }
        pause()
        applyCancelled = false
        var result = ApplyResult()

        let toCompress = queue.filter { decisions[$0.id] == .compress }
        let toSave = toCompress.filter { readyCopies[$0.id] == nil }
        encodesPaused = false
        for item in toSave {
            switch encodeStates[item.id] {
            case nil, .interrupted: encodeStates[item.id] = .waiting
            default: break
            }
        }
        startEncodeWorker()
        if toSave.contains(where: { !(encodeStates[$0.id]?.isFinished ?? true) }) {
            backgroundWork?.continueInBackground()
        }

        while true {
            if applyCancelled {
                applyProgress = nil
                return
            }
            let progress = ApplyProgress.overall(
                states: toSave.map { encodeStates[$0.id] },
                activeFraction: toSave.contains { $0.id == activeEncodeID } ? encodeFraction : 0
            )
            if toSave.allSatisfy({ encodeStates[$0.id]?.isFinished ?? true }) { break }
            applyProgress = progress
            backgroundWork?.update(fraction: progress.fraction, subtitle: Self.progressLabel(progress))
            try? await Task.sleep(for: Self.applyPollInterval)
        }
        guard !applyCancelled else {
            applyProgress = nil
            return
        }
        while isAppInBackground { try? await Task.sleep(for: Self.applyPollInterval) }
        applyProgress = ApplyProgress(index: toSave.count, total: toSave.count, fraction: 1, phase: .saving)

        for item in toSave {
            var failure: VideoCompressionFailure?
            switch encodeStates[item.id] {
            case .ready(let video):
                do {
                    let copy = try await replacer.makeCopy(
                        originalID: item.id, fromFileAt: video.url, expectedDuration: video.duration
                    )
                    readyCopies[item.id] = copy
                    copyBytes[item.id] = video.bytes
                    await keptStore.add([copy.copyID])
                } catch {
                    failure = .saveFailed
                }
                cancelEncode(for: item.id)
            case .failed(let reason):
                failure = reason
            case .waiting, .encoding, .interrupted, nil:
                failure = .encodeFailed
            }
            if let failure {
                result.recordFailure(failure)
                clearDecision(for: item.id)
            }
        }

        let copies = toCompress.compactMap { readyCopies[$0.id] }
        let deleteItems = queue.filter { decisions[$0.id] == .delete }
        let outcome = await replacer.deleteOriginals(of: copies, alsoDeleting: deleteItems.map(\.id))
        for id in outcome.unverifiedOriginalIDs {
            clearDecision(for: id)
            result.recordFailure(.saveFailed)
        }

        let keptIDs = queue.filter { decisions[$0.id] == .keep }.map(\.id)
        await keptStore.add(keptIDs)
        result.keptCount = keptIDs.count
        result.deleteDeclined = outcome.wasDeclined

        for item in toCompress where outcome.deletedIDs.contains(item.id) {
            result.compressedCount += 1
            result.savedBytes += max(0, item.fileBytes - (copyBytes[item.id] ?? item.fileBytes))
        }
        for item in deleteItems where outcome.deletedIDs.contains(item.id) {
            result.deletedCount += 1
            result.savedBytes += item.fileBytes
        }

        resolve(Set(keptIDs).union(outcome.deletedIDs))
        sessionSavedBytes += result.savedBytes
        sessionResolvedCount += result.compressedCount + result.deletedCount + result.keptCount
        applyProgress = nil
        lastResult = result
    }

    /// Stops the apply: the running encode and every queued one end, their
    /// temp files go, and the photo library stays as it was. Choices stay, so
    /// Apply can start them again.
    func cancelApply() {
        guard applyProgress?.phase == .encoding else { return }
        applyCancelled = true
        let unfinished = encodeStates.filter { !$0.value.isFinished }.map(\.key)
        for id in unfinished { cancelEncode(for: id) }
        applyProgress = nil
    }

    var canCancelApply: Bool { applyProgress?.phase == .encoding }

    nonisolated static func progressLabel(_ progress: ApplyProgress) -> String {
        String(localized: "Video \(progress.index) of \(progress.total)")
    }

    /// Videos iOS will ask to delete on apply: replaced originals plus deletes.
    var pendingDeleteCount: Int { pendingCount(.compress) + pendingCount(.delete) }

    private func resolve(_ ids: Set<String>) {
        let currentID = currentItem?.id
        let removedBeforeCursor = queue.prefix(currentIndex).filter { ids.contains($0.id) }.count
        queue.removeAll { ids.contains($0.id) }
        for id in ids {
            decisions[id] = nil
            readyCopies[id] = nil
            copyBytes[id] = nil
            cancelEncode(for: id)
            settingsByID[id] = nil
            skippedIDs.remove(id)
        }
        actionHistory.removeAll { ids.contains($0.id) }
        if let currentID, let index = queue.firstIndex(where: { $0.id == currentID }) {
            currentIndex = index
        } else {
            currentIndex = max(0, min(currentIndex - removedBeforeCursor, queue.count))
        }
    }

    // MARK: - Helpers

    private static func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: timescale)
    }

    private static func fileBytes(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }
}

extension VideoCompressionFailure: Error {}
