import AVFoundation

/// Switches the app audio session between the two modes FlickPic needs.
/// UI sounds use `.ambient` and mix with the user's music, so they obey the
/// silent switch. A video with sound uses `.playback` like the Photos app, so
/// it plays with the silent switch on and pauses other audio.
@MainActor
enum VideoAudioSession {
    enum Mode: Equatable {
        case ambient
        case moviePlayback
    }

    private(set) static var mode: Mode = .ambient

    static func beginMoviePlayback() {
        guard mode != .moviePlayback else { return }
        let session = AVAudioSession.sharedInstance()
        mode = .moviePlayback
        do {
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
        } catch {
            restoreAmbient()
        }
    }

    static func restoreAmbient() {
        guard mode == .moviePlayback else { return }
        mode = .ambient
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.ambient, mode: .default, options: .mixWithOthers)
    }

    /// The session a player needs right now: sound only while it plays unmuted.
    static func update(isPlaying: Bool, isMuted: Bool) {
        if isPlaying && !isMuted {
            beginMoviePlayback()
        } else {
            restoreAmbient()
        }
    }
}
