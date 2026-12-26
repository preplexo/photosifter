import BackgroundTasks
import OSLog
import UIKit

/// Keeps a user-started video encode alive when FlickPic leaves the screen.
///
/// - iOS 26 and later: a `BGContinuedProcessingTask`. iOS shows its progress
///   in a Live Activity and may let it run for minutes. The person can stop it
///   there, and iOS can still end it under load.
/// - Every iOS version: a `UIApplication` background task, which buys about
///   30 seconds before iOS suspends the app.
///
/// Neither one is a promise. When iOS ends the time, `onExpire` runs so the
/// caller can stop the encode and restart it when the app is back.
@MainActor
final class VideoBackgroundWork {
    static let taskIdentifierPrefix = "video-compress"
    private static let backgroundTaskName = "FlickPic video compression"
    private static let progressUnits: Int64 = 1000
    private static let logCategory = "VideoBackgroundWork"
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? logCategory, category: logCategory)

    private var taskID: UIBackgroundTaskIdentifier = .invalid
    private var continuedTask: AnyObject?
    private var latestFraction = 0.0
    private var latestSubtitle = ""
    private let title: String
    private let onExpire: @MainActor () -> Void
    private(set) var isFinished = false
    private var didRequestContinuedTask = false

    init(title: String, subtitle: String, onExpire: @escaping @MainActor () -> Void) {
        self.title = title
        self.latestSubtitle = subtitle
        self.onExpire = onExpire
        taskID = UIApplication.shared.beginBackgroundTask(withName: Self.backgroundTaskName) { [weak self] in
            MainActor.assumeIsolated { self?.backgroundTimeEnded() }
        }
    }

    /// Asks iOS 26 for a continued processing task with a Live Activity.
    /// Only call it right after the person asked for the work, as iOS requires.
    func continueInBackground() {
        guard !isFinished, !didRequestContinuedTask else { return }
        didRequestContinuedTask = true
        if #available(iOS 26.0, *) { submitContinuedTask() }
    }

    /// The identifier iOS sees. Info.plist allows `<bundle id>.video-compress.*`.
    static func makeTaskIdentifier() -> String? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        return [bundleID, taskIdentifierPrefix, UUID().uuidString].joined(separator: ".")
    }

    func update(fraction: Double, subtitle: String) {
        guard !isFinished else { return }
        latestFraction = min(1, max(0, fraction))
        latestSubtitle = subtitle
        if #available(iOS 26.0, *), let task = continuedTask as? BGContinuedProcessingTask {
            Self.report(latestFraction, subtitle: subtitle, to: task)
        }
    }

    func finish(success: Bool) {
        guard !isFinished else { return }
        isFinished = true
        if #available(iOS 26.0, *), let task = continuedTask as? BGContinuedProcessingTask {
            Self.report(success ? 1 : latestFraction, subtitle: latestSubtitle, to: task)
            task.setTaskCompleted(success: success)
        }
        continuedTask = nil
        endBackgroundTask()
    }

    private func backgroundTimeEnded() {
        if continuedTask != nil {
            endBackgroundTask()
        } else {
            expire()
        }
    }

    private func expire() {
        guard !isFinished else { return }
        onExpire()
        finish(success: false)
    }

    private func endBackgroundTask() {
        guard taskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(taskID)
        taskID = .invalid
    }

    @available(iOS 26.0, *)
    private func submitContinuedTask() {
        guard let identifier = Self.makeTaskIdentifier() else { return }
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let task = task as? BGContinuedProcessingTask else { return }
                guard let self, !self.isFinished else {
                    task.setTaskCompleted(success: true)
                    return
                }
                self.attach(task)
            }
        }
        guard registered else {
            Self.log.error("Continued task not registered: \(identifier, privacy: .public)")
            return
        }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: title, subtitle: latestSubtitle)
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
            Self.log.info("Continued task submitted: \(identifier, privacy: .public)")
        } catch {
            Self.log.error("Continued task not submitted: \(error.localizedDescription, privacy: .public)")
        }
    }

    @available(iOS 26.0, *)
    private func attach(_ task: BGContinuedProcessingTask) {
        continuedTask = task
        Self.log.info("Continued task started")
        task.progress.totalUnitCount = Self.progressUnits
        task.expirationHandler = { [weak self] in
            Task { @MainActor in self?.expire() }
        }
        Self.report(latestFraction, subtitle: latestSubtitle, to: task)
    }

    @available(iOS 26.0, *)
    private static func report(_ fraction: Double, subtitle: String, to task: BGContinuedProcessingTask) {
        task.progress.completedUnitCount = Int64((fraction * Double(progressUnits)).rounded())
        task.updateTitle(task.title, subtitle: subtitle)
    }
}
