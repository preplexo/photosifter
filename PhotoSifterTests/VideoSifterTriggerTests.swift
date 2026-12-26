import AVFoundation
import XCTest
@testable import PhotoSifter

private enum TriggerFixtures {
    static let itemID = "video-1"
    static let fourK = VideoSource(
        displaySize: CGSize(width: 3840, height: 2160),
        frameRate: 60,
        duration: 60,
        fileBytes: 400_000_000
    )

    static func settings(
        resolution: VideoResolutionCap = .recommended,
        frameRate: VideoFrameRateCap = .recommended,
        quality: VideoQuality = .recommended
    ) -> VideoCompressionSettings {
        VideoCompressionSettings(duration: fourK.duration, resolution: resolution, frameRate: frameRate, quality: quality)
    }

    static func request(anchor: Double, settings: VideoCompressionSettings = settings()) -> QualitySampleRequest? {
        QualitySampleRequest.make(itemID: itemID, source: fourK, settings: settings, anchor: anchor)
    }
}

final class QualitySampleRequestTests: XCTestCase {
    func testNoSampleWhenNothingIsLowered() {
        let original = TriggerFixtures.settings(resolution: .original, frameRate: .original, quality: .original)
        XCTAssertNil(TriggerFixtures.request(anchor: 0, settings: original))
    }

    func testEverySettingMakesANewSample() throws {
        let base = try XCTUnwrap(TriggerFixtures.request(anchor: 0))
        let resolution = TriggerFixtures.request(anchor: 0, settings: TriggerFixtures.settings(resolution: .p720))
        let frameRate = TriggerFixtures.request(anchor: 0, settings: TriggerFixtures.settings(frameRate: .quarter))
        let quality = TriggerFixtures.request(anchor: 0, settings: TriggerFixtures.settings(quality: .small))
        XCTAssertNotNil(resolution)
        XCTAssertNotNil(frameRate)
        XCTAssertNotNil(quality)
        XCTAssertNotEqual(base, resolution)
        XCTAssertNotEqual(base, frameRate)
        XCTAssertNotEqual(base, quality)
    }

    func testQualityAloneStillMakesASample() {
        let settings = TriggerFixtures.settings(resolution: .original, frameRate: .original, quality: .small)
        XCTAssertNotNil(TriggerFixtures.request(anchor: 0, settings: settings))
    }

    func testANewPointMakesANewSampleStartingThere() throws {
        let first = try XCTUnwrap(TriggerFixtures.request(anchor: 5))
        let second = try XCTUnwrap(TriggerFixtures.request(anchor: 20))
        XCTAssertEqual(first.start, 5)
        XCTAssertEqual(second.start, 20)
        XCTAssertEqual(second.settings.trimEnd - second.start, QualitySampleRequest.length, accuracy: 0.001)
        XCTAssertNotEqual(first, second)
    }

    func testSampleStaysInsideTheTrim() throws {
        var settings = TriggerFixtures.settings()
        settings.trimStart = 10
        settings.trimEnd = 30
        let nearEnd = try XCTUnwrap(TriggerFixtures.request(anchor: 28, settings: settings))
        XCTAssertEqual(nearEnd.start, 20, accuracy: 0.001)
        XCTAssertEqual(nearEnd.settings.trimEnd, 30, accuracy: 0.001)
        let beforeStart = try XCTUnwrap(TriggerFixtures.request(anchor: 2, settings: settings))
        XCTAssertEqual(beforeStart.start, 10, accuracy: 0.001)
    }

    func testShortTrimGivesAShortSample() throws {
        var settings = TriggerFixtures.settings()
        settings.trimStart = 4
        settings.trimEnd = 7
        let request = try XCTUnwrap(TriggerFixtures.request(anchor: 5, settings: settings))
        XCTAssertEqual(request.start, 4, accuracy: 0.001)
        XCTAssertEqual(request.settings.trimEnd, 7, accuracy: 0.001)
    }
}

@MainActor
final class QualitySampleSchedulerTests: XCTestCase {
    private static let delay = Duration.milliseconds(30)
    private static let encodeTime = Duration.milliseconds(150)
    private static let settle = Duration.milliseconds(400)

    private var started: [QualitySampleRequest] = []
    private var ready: [QualitySampleRequest] = []
    private var discarded: [String] = []

    private func makeScheduler() -> QualitySampleScheduler<String> {
        let scheduler = QualitySampleScheduler<String>(delay: Self.delay) { [weak self] request in
            self?.started.append(request)
            try? await Task.sleep(for: Self.encodeTime)
            return Task.isCancelled ? nil : "\(request.start)"
        }
        scheduler.onReady = { [weak self] request, _ in self?.ready.append(request) }
        scheduler.discard = { [weak self] output in self?.discarded.append(output) }
        return scheduler
    }

    private func request(_ anchor: Double) throws -> QualitySampleRequest {
        try XCTUnwrap(TriggerFixtures.request(anchor: anchor))
    }

    func testFirstRequestEncodesOnce() async throws {
        let scheduler = makeScheduler()
        let first = try request(0)
        scheduler.request(first)
        XCTAssertTrue(scheduler.isPending)
        try await Task.sleep(for: Self.settle)
        XCTAssertEqual(started, [first])
        XCTAssertEqual(ready, [first])
        XCTAssertFalse(scheduler.isPending)
    }

    func testTheSameRequestTwiceEncodesOnce() async throws {
        let scheduler = makeScheduler()
        let first = try request(0)
        scheduler.request(first)
        scheduler.request(first)
        try await Task.sleep(for: Self.settle)
        XCTAssertEqual(started, [first])
    }

    func testADragOnlyEncodesTheLastPoint() async throws {
        let scheduler = makeScheduler()
        for anchor in stride(from: 0.0, through: 9.0, by: 1.0) {
            scheduler.request(try request(anchor))
        }
        try await Task.sleep(for: Self.settle)
        XCTAssertEqual(started, [try request(9)])
        XCTAssertEqual(ready, [try request(9)])
    }

    func testANewRequestCancelsTheEncodeInFlight() async throws {
        let scheduler = makeScheduler()
        let old = try request(0)
        let new = try request(20)
        scheduler.request(old)
        try await Task.sleep(for: Self.delay * 2)
        XCTAssertEqual(started, [old])
        scheduler.request(new)
        try await Task.sleep(for: Self.settle)
        XCTAssertEqual(started, [old, new])
        XCTAssertEqual(ready, [new])
    }

    func testCancelStopsEverything() async throws {
        let scheduler = makeScheduler()
        scheduler.request(try request(0))
        scheduler.cancel()
        try await Task.sleep(for: Self.settle)
        XCTAssertTrue(started.isEmpty)
        XCTAssertTrue(ready.isEmpty)
        XCTAssertFalse(scheduler.isPending)
    }
}

final class VideoApplyProgressTests: XCTestCase {
    private typealias VM = VideoSifterViewModel
    private static let done = VM.EncodeState.ready(VM.EncodedVideo(url: URL(fileURLWithPath: "/dev/null"), bytes: 1, duration: 1))

    func testOneBarForTheWholeBatch() {
        let progress = VM.ApplyProgress.overall(
            states: [Self.done, .encoding, .waiting, .waiting, .waiting],
            activeFraction: 0.5
        )
        XCTAssertEqual(progress.index, 2)
        XCTAssertEqual(progress.total, 5)
        XCTAssertEqual(progress.fraction, 0.3, accuracy: 0.0001)
        XCTAssertFalse(progress.isPaused)
        XCTAssertEqual(VM.progressLabel(progress), "Video 2 of 5")
    }

    func testBarNeverGoesBackBetweenVideos() {
        let endOfFirst = VM.ApplyProgress.overall(states: [.encoding, .waiting], activeFraction: 0.99)
        let startOfSecond = VM.ApplyProgress.overall(states: [Self.done, .encoding], activeFraction: 0)
        XCTAssertGreaterThan(startOfSecond.fraction, endOfFirst.fraction)
    }

    func testFailedCountsAsDoneAndInterruptedPauses() {
        let progress = VM.ApplyProgress.overall(
            states: [.failed(.encodeFailed), .interrupted, .waiting],
            activeFraction: 0.7
        )
        XCTAssertEqual(progress.index, 2)
        XCTAssertEqual(progress.fraction, 1.0 / 3.0, accuracy: 0.0001)
        XCTAssertTrue(progress.isPaused)
    }

    func testInterruptedIsNotFinished() {
        XCTAssertFalse(VM.EncodeState.interrupted.isFinished)
    }

    func testBackgroundBreaksArePausesNotFailures() {
        let interrupted = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.operationInterrupted.rawValue)
        let other = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue)
        XCTAssertTrue(VM.isInterruption(error: interrupted, wentToBackground: false, backgroundTimeEnded: false))
        XCTAssertTrue(VM.isInterruption(error: other, wentToBackground: true, backgroundTimeEnded: false))
        XCTAssertTrue(VM.isInterruption(error: nil, wentToBackground: false, backgroundTimeEnded: true))
        XCTAssertFalse(VM.isInterruption(error: other, wentToBackground: false, backgroundTimeEnded: false))
        XCTAssertFalse(VM.isInterruption(error: nil, wentToBackground: false, backgroundTimeEnded: false))
    }
}

final class VideoCopyTests: XCTestCase {
    func testFailureSummaryCountsEveryVideo() {
        var result = VideoSifterViewModel.ApplyResult()
        result.recordFailure(.encodeFailed)
        result.recordFailure(.encodeFailed)
        result.recordFailure(.encodeFailed)
        XCTAssertEqual(result.failedCount, 3)
        XCTAssertEqual(result.failureSummary, "3 videos could not be compressed.")
    }

    func testOneFailureKeepsItsOwnReason() {
        var result = VideoSifterViewModel.ApplyResult()
        result.recordFailure(.notSmaller)
        XCTAssertEqual(result.failureSummary, VideoCompressionFailure.notSmaller.message)
    }

    func testSharedReasonIsAdded() throws {
        var result = VideoSifterViewModel.ApplyResult()
        result.recordFailure(.saveFailed)
        result.recordFailure(.saveFailed)
        let summary = try XCTUnwrap(result.failureSummary)
        XCTAssertTrue(summary.hasPrefix("2 videos could not be compressed."))
        XCTAssertTrue(summary.hasSuffix(try XCTUnwrap(VideoCompressionFailure.saveFailed.pluralReason)))
    }

    func testMixedReasonsShowOnlyTheCount() {
        var result = VideoSifterViewModel.ApplyResult()
        result.recordFailure(.saveFailed)
        result.recordFailure(.notSmaller)
        XCTAssertEqual(result.failureSummary, "2 videos could not be compressed.")
    }

    func testNoFailureNoSummary() {
        XCTAssertNil(VideoSifterViewModel.ApplyResult().failureSummary)
    }

    func testDurationsUseTheSystemFormat() {
        XCTAssertEqual(VideoFormat.duration(5), "0:05")
        XCTAssertEqual(VideoFormat.duration(75), "1:15")
        XCTAssertEqual(VideoFormat.duration(3725), "1:02:05")
    }

    func testBytesUseTheSystemFormat() {
        XCTAssertEqual(VideoFormat.bytes(1_500_000), Int64(1_500_000).formatted(.byteCount(style: .file)))
    }
}
