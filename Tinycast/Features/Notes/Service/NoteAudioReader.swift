import AVFoundation

enum NoteAudioReader {
    static let sampleRate = 16_000.0
    static let maximumChunkDuration = 60.0
    private static let bufferFrames: AVAudioFrameCount = 8_192

    enum Failure: LocalizedError {
        case unreadable, empty, invalidRange, destinationExists

        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "The audio file could not be read.")
            case .empty: String(localized: "The recording contains no audio.")
            case .invalidRange: String(localized: "The requested audio segment is invalid.")
            case .destinationExists: String(localized: "A recording already exists at this location.")
            }
        }
    }

    @concurrent
    static func inspect(_ url: URL) async throws -> TimeInterval {
        try Task.checkCancellation()
        let file = try open(url)
        defer { file.close() }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    @concurrent
    static func read(
        _ url: URL, offsetSeconds: TimeInterval, durationSeconds: TimeInterval
    ) async throws -> [Float] {
        try Task.checkCancellation()
        guard offsetSeconds.isFinite, offsetSeconds >= 0,
            durationSeconds.isFinite, durationSeconds > 0,
            durationSeconds <= maximumChunkDuration
        else { throw Failure.invalidRange }
        let file = try open(url)
        defer { file.close() }
        let duration = Double(file.length) / file.processingFormat.sampleRate
        guard offsetSeconds < duration else { return [] }
        file.framePosition = AVAudioFramePosition(offsetSeconds * file.processingFormat.sampleRate)
        let frames = min(
            file.length - file.framePosition,
            AVAudioFramePosition(ceil(durationSeconds * file.processingFormat.sampleRate)))
        var samples: [Float] = []
        samples.reserveCapacity(Int(ceil(durationSeconds * sampleRate)))
        try convert(file, frames: frames) { buffer in
            guard let channel = buffer.floatChannelData?[0] else { throw Failure.unreadable }
            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        }
        let limit = Int(ceil(durationSeconds * sampleRate))
        return samples.count > limit ? Array(samples.prefix(limit)) : samples
    }

    @concurrent
    static func importAudio(from source: URL, to destination: URL) async throws -> TimeInterval {
        try Task.checkCancellation()
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw Failure.destinationExists
        }
        let input = try open(source)
        defer { input.close() }
        let staging = destination.deletingLastPathComponent()
            .appending(path: ".\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: staging) }
        let format = try outputFormat()
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let output = try AVAudioFile(
            forWriting: staging, settings: settings,
            commonFormat: .pcmFormatFloat32, interleaved: false)
        defer { output.close() }
        try convert(input, frames: input.length) { try output.write(from: $0) }
        let duration = Double(output.length) / sampleRate
        output.close()
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: staging, to: destination)
        return duration
    }

    private static func open(_ url: URL) throws -> AVAudioFile {
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard file.processingFormat.sampleRate.isFinite, file.processingFormat.sampleRate > 0,
            file.processingFormat.channelCount > 0
        else { throw Failure.unreadable }
        guard file.length > 0 else { throw Failure.empty }
        return file
    }

    static func outputFormat() throws -> AVAudioFormat {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)
        else { throw Failure.unreadable }
        return format
    }

    private static func convert(
        _ file: AVAudioFile, frames: AVAudioFramePosition,
        consume: (AVAudioPCMBuffer) throws -> Void
    ) throws {
        let format = try outputFormat()
        guard let converter = AVAudioConverter(from: file.processingFormat, to: format),
            let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: bufferFrames),
            let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: bufferFrames)
        else { throw Failure.unreadable }
        var remaining = frames
        var readFailure: (any Error)?
        while true {
            try Task.checkCancellation()
            var conversionError: NSError?
            let result = converter.convert(to: output, error: &conversionError) { requested, status in
                guard remaining > 0, readFailure == nil else {
                    status.pointee = .endOfStream
                    return nil
                }
                do {
                    try Task.checkCancellation()
                    let count = min(AVAudioFrameCount(min(remaining, Int64(bufferFrames))), requested)
                    try file.read(into: input, frameCount: count)
                    remaining -= Int64(input.frameLength)
                    if input.frameLength == 0 {
                        remaining = 0
                        status.pointee = .endOfStream
                        return nil
                    }
                    status.pointee = .haveData
                    return input
                } catch {
                    readFailure = error
                    status.pointee = .endOfStream
                    return nil
                }
            }
            if let readFailure { throw readFailure }
            if let conversionError { throw conversionError }
            guard result != .error else { throw Failure.unreadable }
            if output.frameLength > 0 { try consume(output) }
            if result == .endOfStream { return }
            guard output.frameLength > 0 || remaining > 0 else { throw Failure.unreadable }
        }
    }
}
