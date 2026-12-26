import AVFoundation

/// Smooth scrubbing as in Apple's QA1820: one exact seek in flight at a time,
/// and only the newest target is kept while it runs. A drag that fires many
/// events then shows the frame under the finger instead of a seek backlog.
@MainActor
final class PlayerSeekChaser {
    private weak var player: AVPlayer?
    private var chaseTime: CMTime?
    private(set) var isSeeking = false

    init(player: AVPlayer) {
        self.player = player
    }

    func seek(to time: CMTime) {
        chaseTime = time
        guard !isSeeking else { return }
        seekToChaseTime()
    }

    private func seekToChaseTime() {
        guard let player, let target = chaseTime else {
            isSeeking = false
            return
        }
        isSeeking = true
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.seekFinished(target) }
        }
    }

    private func seekFinished(_ target: CMTime) {
        if let chaseTime, CMTimeCompare(chaseTime, target) != 0 {
            seekToChaseTime()
        } else {
            chaseTime = nil
            isSeeking = false
        }
    }

    func reset() {
        chaseTime = nil
        isSeeking = false
    }
}
