import AVFoundation
import Combine

/// Own audio only for the current session. Changing a board cancels any
/// queued speech, even when the first synthesis window is still rendering.
@MainActor final class BoardSpeech: NSObject, ObservableObject, AVAudioPlayerDelegate {
    let voice = ReadAloud()
    @Published private(set) var playbackError: String?
    @Published private var clip: AVAudioPlayer?
    var playingClip: Bool { clip != nil }

    func playFile(_ url: URL) {
        playClip { try AVAudioPlayer(contentsOf: url) }
    }

    func playRecording(_ bytes: Data) {
        playClip { try AVAudioPlayer(data: bytes) }
    }

    private func playClip(_ load: () throws -> AVAudioPlayer) {
        leaveSource()
        do {
            let player = try load()
            player.delegate = self
            clip = player
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
            try audio.setActive(true)
            guard player.play() else { throw URLError(.cannotDecodeContentData) }
        } catch {
            leaveSource()
            playbackError = "Couldn’t play the recording."
        }
    }

    func play(_ text: String) {
        leaveSource()
        voice.start(text)
    }

    func leaveSource() {
        playbackError = nil
        if let clip {
            clip.stop()
            self.clip = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        if voice.active || !voice.status.isEmpty { voice.stop() }
    }

    func close() {
        leaveSource()
        voice.close()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard clip === player else { return }
            leaveSource()
            if !flag { playbackError = "Couldn’t play the recording." }
        }
    }
}
