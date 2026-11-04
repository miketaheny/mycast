import AVFoundation
import CoreMedia
import Synchronization

@MainActor
final class NoteAudioCapture {
    enum Failure: LocalizedError {
        case microphoneDenied, microphoneUnavailable, unavailable, alreadyRecording

        var errorDescription: String? {
            switch self {
            case .microphoneDenied:
                String(localized: "Allow Tinycast to use the microphone in System Settings.")
            case .microphoneUnavailable: String(localized: "No microphone is available.")
            case .unavailable: String(localized: "Couldn't start recording from this microphone.")
            case .alreadyRecording: String(localized: "A note recording is already in progress.")
            }
        }
    }

    var onProgress: ((TimeInterval, Float) -> Void)?
    var onFailure: ((String) -> Void)?
    private var session: AVCaptureSession?
    private var writer: Writer?
    private var output: AVCaptureAudioDataOutput?
    private var startTask: Task<Void, Never>?
    private var stopTask: Task<Void, Error>?
    private var observers: [NotificationToken] = []
    private var generation = UUID()
    private var starting = false
    private var failure: String?

    func start(to url: URL, microphoneID: String?) async throws {
        guard session == nil, !starting, stopTask == nil else { throw Failure.alreadyRecording }
        starting = true
        let operation = UUID()
        generation = operation
        failure = nil
        defer { if generation == operation { starting = false } }
        let permission = AVCaptureDevice.authorizationStatus(for: .audio)
        let granted = permission == .notDetermined
            ? try await Self.requestPermission { AVCaptureDevice.requestAccess(for: .audio, completionHandler: $0) }
            : permission == .authorized
        try Task.checkCancellation()
        guard generation == operation else { throw CancellationError() }
        guard granted else { throw Failure.microphoneDenied }
        let devices = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
        let device = microphoneID.flatMap { id in devices.first { $0.uniqueID == id } }
            ?? (microphoneID == nil ? AVCaptureDevice.default(for: .audio) : nil)
        guard let device else { throw Failure.microphoneUnavailable }
        let input = try AVCaptureDeviceInput(device: device)
        let capture = AVCaptureSession()
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = try NoteAudioReader.outputFormat().settings
        guard capture.canAddInput(input), capture.canAddOutput(output) else { throw Failure.unavailable }
        capture.addInput(input)
        capture.addOutput(output)
        let writer = try await Writer.make(at: url) { [weak self] duration, level in
            Task { @MainActor [weak self] in
                guard let self, self.generation == operation else { return }
                self.onProgress?(duration, level)
            }
        } onFailure: { [weak self] message in
            Task { @MainActor [weak self] in self?.failed(message, operation: operation) }
        }
        guard !Task.isCancelled, generation == operation else {
            try await writer.finish()
            throw CancellationError()
        }
        output.setSampleBufferDelegate(writer, queue: writer.queue)
        self.writer = writer
        self.output = output
        session = capture
        observe(capture, operation: operation)
        let box = SessionBox(session: capture)
        let start = Task.detached { box.session.startRunning() }
        startTask = start
        await start.value
        guard generation == operation else { throw CancellationError() }
        startTask = nil
        guard !Task.isCancelled, capture.isRunning, failure == nil else {
            let cancelled = Task.isCancelled
            try await stop()
            if cancelled { throw CancellationError() }
            throw Failure.unavailable
        }
    }

    func stop() async throws {
        if let stopTask { try await stopTask.value; return }
        generation = UUID()
        starting = false
        let start = startTask
        let session = session
        let output = output
        let writer = writer
        let failure = failure
        self.session = nil
        self.output = nil
        self.writer = nil
        observers.removeAll()
        let task = Task {
            await start?.value
            if let session {
                let box = SessionBox(session: session)
                await Task.detached { box.session.stopRunning() }.value
            }
            output?.setSampleBufferDelegate(nil, queue: nil)
            try await writer?.finish()
            if let failure { throw CaptureFailure(message: failure) }
        }
        stopTask = task
        defer { stopTask = nil }
        try await task.value
    }

    static func requestPermission(
        using request: (@escaping @Sendable (Bool) -> Void) -> Void
    ) async throws -> Bool {
        let state = Mutex<(continuation: CheckedContinuation<Bool, Error>?, finished: Bool)>((nil, false))
        let granted = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let installed = state.withLock { state in
                    guard !state.finished else { return false }
                    state.continuation = continuation
                    return true
                }
                guard installed else { continuation.resume(throwing: CancellationError()); return }
                request { granted in
                    let continuation = state.withLock { state in
                        guard !state.finished else { return Optional<CheckedContinuation<Bool, Error>>.none }
                        state.finished = true
                        defer { state.continuation = nil }
                        return state.continuation
                    }
                    continuation?.resume(returning: granted)
                }
            }
        } onCancel: {
            let continuation = state.withLock { state in
                state.finished = true
                defer { state.continuation = nil }
                return state.continuation
            }
            continuation?.resume(throwing: CancellationError())
        }
        try Task.checkCancellation()
        return granted
    }

    private func failed(_ message: String, operation: UUID) {
        guard generation == operation, failure == nil else { return }
        failure = message
        Task { [weak self] in
            guard let self else { return }
            do { try await stop() } catch {}
            guard failure == message else { return }
            onFailure?(message)
        }
    }

    private func observe(_ capture: AVCaptureSession, operation: UUID) {
        let center = NotificationCenter.default
        observers = [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification]
            .map { name in
                NotificationToken(
                    center.addObserver(forName: name, object: capture, queue: nil) { [weak self] note in
                        let message = (note.userInfo?[AVCaptureSessionErrorKey] as? NSError)?
                            .localizedDescription ?? String(localized: "The note recording was interrupted.")
                        Task { @MainActor [weak self] in self?.failed(message, operation: operation) }
                    }, center: center)
            }
    }

    private struct CaptureFailure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    // Configuration finishes before the serialized off-main start and stop calls.
    private struct SessionBox: @unchecked Sendable {
        let session: AVCaptureSession
    }

    // The capture delegate queue owns the file and all mutable recording state.
    private final class Writer: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
        let queue = DispatchQueue(label: "com.tinycast.notes.audio")
        private let file: AVAudioFile
        private var failure: (any Error)?
        private var frames: Int64 = 0
        private var lastProgress: Int64 = 0
        private let onProgress: @Sendable (TimeInterval, Float) -> Void
        private let onFailure: @Sendable (String) -> Void

        @concurrent
        static func make(
            at url: URL, onProgress: @escaping @Sendable (TimeInterval, Float) -> Void,
            onFailure: @escaping @Sendable (String) -> Void
        ) async throws -> Writer {
            guard !FileManager.default.fileExists(atPath: url.path) else {
                throw NoteAudioReader.Failure.destinationExists
            }
            let format = try NoteAudioReader.outputFormat()
            var settings = format.settings
            settings[AVLinearPCMIsNonInterleaved] = false
            let file = try AVAudioFile(
                forWriting: url, settings: settings,
                commonFormat: .pcmFormatFloat32, interleaved: false)
            return Writer(file: file, onProgress: onProgress, onFailure: onFailure)
        }

        private init(
            file: AVAudioFile, onProgress: @escaping @Sendable (TimeInterval, Float) -> Void,
            onFailure: @escaping @Sendable (String) -> Void
        ) {
            self.file = file
            self.onProgress = onProgress
            self.onFailure = onFailure
        }

        func captureOutput(
            _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
            from connection: AVCaptureConnection
        ) {
            guard failure == nil else { return }
            do {
                guard let description = CMSampleBufferGetFormatDescription(sampleBuffer) else {
                    throw NoteAudioReader.Failure.unreadable
                }
                let format = AVAudioFormat(cmAudioFormatDescription: description)
                guard format.commonFormat == .pcmFormatFloat32,
                    format.sampleRate == NoteAudioReader.sampleRate, format.channelCount == 1
                else { throw NoteAudioReader.Failure.unreadable }
                let count = CMSampleBufferGetNumSamples(sampleBuffer)
                guard count > 0, count <= Int(Int32.max),
                    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(count))
                else { throw NoteAudioReader.Failure.unreadable }
                buffer.frameLength = UInt32(count)
                let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
                    sampleBuffer, at: 0, frameCount: Int32(count), into: buffer.mutableAudioBufferList)
                guard status == noErr else { throw NoteAudioReader.Failure.unreadable }
                try file.write(from: buffer)
                frames += Int64(count)
                guard frames - lastProgress >= 1_600, let samples = buffer.floatChannelData?[0] else { return }
                lastProgress = frames
                var energy: Float = 0
                for index in 0..<count { energy += samples[index] * samples[index] }
                onProgress(Double(frames) / NoteAudioReader.sampleRate, min(1, sqrt(energy / Float(count)) * 4))
            } catch {
                failure = error
                onFailure(error.localizedDescription)
            }
        }

        func finish() async throws {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                queue.async {
                    self.file.close()
                    if let failure = self.failure { continuation.resume(throwing: failure) } else { continuation.resume() }
                }
            }
        }
    }
}
