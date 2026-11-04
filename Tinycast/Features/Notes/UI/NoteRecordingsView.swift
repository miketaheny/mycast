import SwiftUI

struct NoteRecordingsView: View {
    @Environment(NoteRecordingCoordinator.self) private var recordings
    @Environment(NotesCoordinator.self) private var notes

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            toolbar
            if let record = recordings.selected {
                NoteRecordingDetailView(record: record)
                    .siriContext(record: SiriRecord(
                        id: record.id.uuidString, kind: .recording, title: record.title, text: record.transcript))
            } else {
                library
            }
            if let activity = recordings.activity {
                HStack(spacing: Theme.Spacing.md) {
                    ProgressView().controlSize(.small)
                    Text(activity).lineLimit(1)
                    Spacer(minLength: 0)
                    if recordings.canCancelProcessing {
                        Button("Cancel", action: recordings.cancelProcessing).buttonStyle(.plain)
                    }
                }
                .font(Theme.Typography.rowTrailing)
                .foregroundStyle(Theme.Colors.textSecondary)
                if let model = recordings.generationModel {
                    Text(model).font(Theme.Typography.rowTrailing).foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            if let failure = recordings.failure {
                Text(failure)
                    .font(Theme.Typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if recordings.canRetryPrivateCloud {
                    HStack {
                        Button("Retry PCC", action: recordings.retryPrivateCloud)
                        Button("Use On This Mac", action: recordings.retryOnDevice)
                    }
                    .buttonStyle(.plain)
                    .disabled(recordings.isBusy)
                }
            }
        }
        .padding(.horizontal, Theme.Size.noteEditorInset)
        .padding(.bottom, Theme.Spacing.lg)
    }

    private var toolbar: some View {
        HStack(spacing: Theme.Spacing.md) {
            NoteRecordingButton(symbol: "chevron.left", label: String(localized: "Back")) {
                if recordings.selectedID == nil { notes.toggleRecordings() } else { recordings.select(nil) }
            }
            if recordings.isRecording {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(Self.time(context.date.timeIntervalSince(recordings.startedAt ?? context.date)))
                        .monospacedDigit()
                        .font(Theme.Typography.bar)
                        .accessibilityLabel("Recording duration")
                }
                Spacer(minLength: 0)
                Button("Stop Recording", action: recordings.stopRecording)
                    .buttonStyle(.plain)
                    .disabled(recordings.isBusy)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .frame(height: Theme.Size.barButtonHeight)
                    .frosted(in: Capsule())
            } else {
                Text("Recordings").font(Theme.Typography.bar)
                Spacer(minLength: 0)
                HStack(spacing: Theme.Spacing.xxs) {
                    NoteRecordingButton(symbol: "mic", label: String(localized: "New Recording")) {
                        recordings.startRecording()
                    }
                    NoteRecordingButton(symbol: "square.and.arrow.down", label: String(localized: "Import Recording")) {
                        recordings.importAudio()
                    }
                }
                .padding(Theme.Spacing.xs)
                .frosted(in: Capsule())
                .disabled(recordings.isBusy)
            }
        }
        .frame(height: Theme.Size.bottomBarHeight)
    }

    private var library: some View {
        VStack(spacing: Theme.Spacing.md) {
            @Bindable var recordings = recordings
            HStack(spacing: Theme.Spacing.sm) {
                SymbolImage(name: "magnifyingglass", size: Theme.Size.noteGlyph)
                TextField("Search recordings…", text: $recordings.searchQuery)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Search Recordings")
            }
            .foregroundStyle(Theme.Colors.textSecondary)
            if recordings.visibleRecordings.isEmpty {
                VStack(spacing: Theme.Spacing.lg) {
                    SymbolImage(name: "waveform", size: Theme.Size.noteEmptyGlyph)
                    Text(recordings.searchQuery.isEmpty
                        ? String(localized: "No Recordings") : String(localized: "No recordings found"))
                        .font(Theme.Typography.rowTitle)
                    Text("Record or import audio, then turn it into notes.")
                        .font(Theme.Typography.rowTrailing)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: Theme.Spacing.xs) {
                        ForEach(recordings.visibleRecordings) { record in
                            Button { recordings.select(record.id) } label: {
                                HStack(spacing: Theme.Spacing.md) {
                                    SymbolImage(name: "waveform", size: Theme.Size.noteGlyph)
                                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                        Text(record.title).font(Theme.Typography.rowTitle).lineLimit(1)
                                        Text(record.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                                            .font(Theme.Typography.rowTrailing)
                                            .foregroundStyle(Theme.Colors.textTertiary)
                                    }
                                    Spacer(minLength: 0)
                                    Text(Self.time(record.duration))
                                        .monospacedDigit()
                                        .font(Theme.Typography.rowTrailing)
                                        .foregroundStyle(Theme.Colors.textSecondary)
                                    SymbolImage(name: "chevron.right", size: Theme.Size.noteGlyph)
                                        .foregroundStyle(Theme.Colors.textTertiary)
                                }
                                .padding(Theme.Spacing.md)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .overflowFade()
            }
        }
    }

    static func time(_ seconds: TimeInterval) -> String {
        let value = seconds.isFinite ? Int(min(Double(Int.max / 2), max(0, seconds))) : 0
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

private struct NoteRecordingDetailView: View {
    let record: NoteRecording
    @Environment(NoteRecordingCoordinator.self) private var recordings

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.md) {
                Text(record.title).font(Theme.Typography.noteTitle).lineLimit(1)
                Spacer(minLength: 0)
                NoteRecordingButton(symbol: "folder", label: String(localized: "Show Recording in Finder")) {
                    recordings.revealAudio()
                }
                NoteRecordingButton(symbol: "trash", label: String(localized: "Move to Trash")) {
                    recordings.trashSelected()
                }
                .disabled(recordings.isBusy || recordings.isRecording)
            }
            if recordings.recordingID != record.id {
                player
            } else {
                Text("Recording is saved locally as you speak.")
                    .font(Theme.Typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            if let failure = record.failure {
                Text(failure)
                    .font(Theme.Typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .textSelection(.enabled)
            }
            tabs
            ScrollView {
                Group {
                    if recordings.showsSummary, !record.summary.isEmpty {
                        MarkdownView(blocks: MarkdownBlock.parse(record.summary))
                    } else if !record.transcript.isEmpty {
                        Text(verbatim: record.transcript)
                            .font(Font(NoteMarkdownTypography.body))
                    } else {
                        Text("Your transcript will appear here.")
                            .foregroundStyle(Theme.Colors.textTertiary)
                            .font(Theme.Typography.rowTitle)
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .overflowFade()
            actions
        }
    }

    private var player: some View {
        HStack(spacing: Theme.Spacing.md) {
            NoteRecordingButton(
                symbol: recordings.playback.isPlaying ? "pause.fill" : "play.fill",
                label: recordings.playback.isPlaying ? String(localized: "Pause") : String(localized: "Play Recording")
            ) { recordings.togglePlayback() }
            .disabled(recordings.isRecording)
            Slider(
                value: Binding(
                    get: { recordings.playback.position },
                    set: { recordings.playback.seek(to: $0) }),
                in: 0...max(1, recordings.playback.duration > 0 ? recordings.playback.duration : record.duration)
            )
            .accessibilityLabel("Playback Position")
            .disabled(recordings.playback.duration == 0)
            Text(NoteRecordingsView.time(recordings.playback.position))
                .font(Theme.Typography.rowTrailing).monospacedDigit()
        }
    }

    private var tabs: some View {
        HStack(spacing: Theme.Spacing.lg) {
            Button("Transcript") { recordings.showsSummary = false }
                .foregroundStyle(recordings.showsSummary ? Theme.Colors.textTertiary : Theme.Colors.textPrimary)
            Button("AI Notes") { recordings.showsSummary = true }
                .foregroundStyle(recordings.showsSummary ? Theme.Colors.textPrimary : Theme.Colors.textTertiary)
                .disabled(record.summary.isEmpty)
            Spacer(minLength: 0)
            if recordings.showsSummary, !record.summaryIsCurrent {
                Text("Previous version").foregroundStyle(Theme.Colors.textSecondary)
            }
            if recordings.showsSummary, let model = record.summaryModel {
                Text(model).foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .font(Theme.Typography.bar)
        .buttonStyle(.plain)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            @Bindable var recordings = recordings
            if !record.transcript.isEmpty {
                Toggle("Include the open note", isOn: $recordings.includesOpenNote)
                    .toggleStyle(.checkbox)
                    .font(Theme.Typography.rowTrailing)
                Button(recordings.modelDescription, action: recordings.openAISettings)
                    .buttonStyle(.plain)
                    .font(Theme.Typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.lg) {
                    actionButtons
                }
                .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    actionButtons
                }
            }
            .font(Theme.Typography.bar)
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: Theme.Size.bottomBarHeight)
            if !record.transcript.isEmpty, let reason = recordings.generationUnavailableReason {
                Text(reason)
                    .font(Theme.Typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            if !record.transcript.isEmpty {
                Button("Open as Note", action: recordings.openAsNote)
                    .font(Theme.Typography.bar)
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        if recordings.hasTranscriptionModel {
            Button("Transcribe", action: recordings.transcribeSelected)
                .disabled(recordings.isBusy || recordings.isRecording)
        } else {
            Button("Dictation Settings", action: recordings.openDictationSettings)
        }
        if !record.transcript.isEmpty {
            Button("Generate AI Notes", action: recordings.generateNotes)
                .disabled(recordings.isBusy || recordings.isRecording || recordings.generationUnavailableReason != nil)
            if recordings.generationUnavailableReason != nil {
                Button("Use On This Mac", action: recordings.retryOnDevice)
                    .disabled(recordings.isBusy || recordings.isRecording)
            }
        }
    }
}

private struct NoteRecordingButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        BarButton(action: action) { SymbolImage(name: symbol, size: Theme.Size.noteGlyph) }
            .foregroundStyle(Theme.Colors.textSecondary)
            .accessibilityLabel(label)
            .help(label)
    }
}
