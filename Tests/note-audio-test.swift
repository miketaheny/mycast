import AVFoundation
import Foundation

@main
struct NoteAudioTest {
    @MainActor
    static func main() async throws {
        try await permissionCancellation()
        let root = FileManager.default.temporaryDirectory.appending(path: "note-audio-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appending(path: "source.wav")
        try fixture(at: source, seconds: 135)
        let inspected = try await NoteAudioReader.inspect(source)
        expect(abs(inspected - 135) < 0.001, "Source duration")

        let destination = root.appending(path: "imported.caf")
        let imported = try await NoteAudioReader.importAudio(from: source, to: destination)
        expect(abs(imported - 135) < 0.01, "Import preserves all audio beyond two chunks")
        let format = try AVAudioFile(forReading: destination).processingFormat
        expect(format.sampleRate == 16_000 && format.channelCount == 1, "Normalized mono 16 kHz")
        var total = 0
        for offset in stride(from: 0.0, to: imported, by: 60) {
            let samples = try await NoteAudioReader.read(destination, offsetSeconds: offset, durationSeconds: 60)
            expect(samples.count <= 960_000, "Bounded chunk")
            expect(samples.allSatisfy(\.isFinite), "Finite audio")
            total += samples.count
        }
        expect(abs(total - 135 * 16_000) < 10, "Chunk coverage without overlap")
        let first = try await NoteAudioReader.read(source, offsetSeconds: 0, durationSeconds: 1)
        let later = try await NoteAudioReader.read(source, offsetSeconds: 100, durationSeconds: 1)
        expect(abs(first.reduce(0, +) / Float(first.count) - 0.1) < 0.01, "Stereo resampling")
        expect(abs(later.reduce(0, +) / Float(later.count) - 0.2) < 0.01, "Seeking in source format")
        let tail = try await NoteAudioReader.read(destination, offsetSeconds: 134.5, durationSeconds: 60)
        expect(abs(tail.count - 8_000) < 10, "Short final chunk")
        let beyond = try await NoteAudioReader.read(destination, offsetSeconds: 500, durationSeconds: 60)
        expect(beyond.isEmpty, "End of recording")

        for (offset, duration) in [(-1.0, 1.0), (0, 61), (0, 0), (.infinity, 1), (0, .nan)] {
            do {
                _ = try await NoteAudioReader.read(source, offsetSeconds: offset, durationSeconds: duration)
                fatalError("Invalid range was accepted")
            } catch NoteAudioReader.Failure.invalidRange {}
        }
        let existing = try Data(contentsOf: destination)
        do {
            _ = try await NoteAudioReader.importAudio(from: source, to: destination)
            fatalError("Existing destination replaced")
        } catch NoteAudioReader.Failure.destinationExists {}
        try expect(Data(contentsOf: destination) == existing, "Existing audio preserved")

        let cancelledDestination = root.appending(path: "cancelled.caf")
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await NoteAudioReader.importAudio(from: source, to: cancelledDestination)
        }
        do { _ = try await cancelled.value; fatalError("Cancelled import completed") } catch is CancellationError {}
        expect(!FileManager.default.fileExists(atPath: cancelledDestination.path), "Cancelled import unpublished")
        let corrupt = root.appending(path: "corrupt.caf")
        try Data("not audio".utf8).write(to: corrupt)
        do { _ = try await NoteAudioReader.inspect(corrupt); fatalError("Corrupt audio accepted") } catch {}

        let capture = NoteAudioCapture()
        try await capture.stop()
        try await capture.stop()
        try await openCAF(at: root.appending(path: "in-progress.caf"))
        let remaining = try FileManager.default.contentsOfDirectory(atPath: root.path)
        expect(!remaining.contains { $0.hasPrefix(".") }, "No abandoned import staging files")
        print("Note audio bounded reads, normalization, seeking, cancellation, and preservation passed")
    }

    @MainActor
    private static func permissionCancellation() async throws {
        var reply: (@Sendable (Bool) -> Void)?
        let operation = Task {
            try await NoteAudioCapture.requestPermission { reply = $0 }
        }
        for _ in 0..<100 where reply == nil { await Task.yield() }
        expect(reply != nil, "Permission request entered its fixture callback")
        operation.cancel()
        do {
            _ = try await operation.value
            fatalError("Cancelled permission request returned a value")
        } catch is CancellationError {}
        reply?(true)
        reply?(false)
        let denied = try await NoteAudioCapture.requestPermission { $0(false) }
        expect(!denied, "Microphone denial remains an ordinary permission result")
        let early = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await NoteAudioCapture.requestPermission { _ in
                fatalError("Already cancelled request reached the permission API")
            }
        }
        do { _ = try await early.value; fatalError("Early cancellation returned") } catch is CancellationError {}
    }

    private static func fixture(at url: URL, seconds: Int) throws {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false)!
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let file = try AVAudioFile(forWriting: url, settings: settings)
        defer { file.close() }
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000)!
        buffer.frameLength = buffer.frameCapacity
        for second in 0..<seconds {
            for channel in 0..<2 {
                for frame in 0..<Int(buffer.frameLength) {
                    buffer.floatChannelData![channel][frame] = second < 60 ? 0.1 : 0.2
                }
            }
            try file.write(from: buffer)
        }
    }

    private static func openCAF(at url: URL) async throws {
        let format = try NoteAudioReader.outputFormat()
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let file = try AVAudioFile(forWriting: url, settings: settings)
        defer { file.close() }
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000)!
        buffer.frameLength = buffer.frameCapacity
        for frame in 0..<16_000 { buffer.floatChannelData![0][frame] = 0.1 }
        for _ in 0..<5 { try file.write(from: buffer) }
        let duration = try await NoteAudioReader.inspect(url)
        expect(duration >= 4, "Open CAF retains recoverable audio before finalization")
    }

    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) rethrows {
        if try !condition() { fatalError(message) }
    }
}
