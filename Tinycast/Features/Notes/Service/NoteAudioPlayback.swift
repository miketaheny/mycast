import AVFoundation
import Observation

@MainActor
@Observable
final class NoteAudioPlayback: NSObject, AVAudioPlayerDelegate {
    private(set) var isPlaying = false
    private(set) var position: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    var onFailure: ((String) -> Void)?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var url: URL?

    isolated deinit { ticker?.cancel(); player?.stop() }

    func toggle(_ url: URL) throws {
        if self.url != url {
            stop()
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            self.player = player
            self.url = url
            duration = player.duration
        }
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
            ticker?.cancel()
            ticker = nil
            return
        }
        guard player.play() else { throw CocoaError(.fileReadCorruptFile) }
        isPlaying = true
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard let self, let player = self.player else { return }
                self.position = player.currentTime
            }
        }
    }

    func seek(to seconds: TimeInterval) {
        position = min(max(0, seconds), duration)
        player?.currentTime = position
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        player?.stop()
        player = nil
        url = nil
        isPlaying = false
        position = 0
        duration = 0
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == identity else { return }
            self.isPlaying = false
            self.position = 0
            self.ticker?.cancel()
            self.ticker = nil
            if !flag { self.onFailure?(String(localized: "Couldn't play this recording.")) }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        let identity = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            guard let self, let current = self.player, ObjectIdentifier(current) == identity else { return }
            self.stop()
            self.onFailure?(String(localized: "Couldn't play this recording."))
        }
    }
}
