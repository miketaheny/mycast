import AppIntents
import SwiftUI

struct SiriClipSearchResultView: View {
    let records: [SiriRecord]
    let total: Int
    let scope: String
    private var visibleCount: Int { min(records.count, 5) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Found \(total) saved clips").font(.headline)
            if total > visibleCount {
                Text("Showing the first \(visibleCount) results.")
                Text("Narrow the search for more.")
            }
            ForEach(Array(records.prefix(visibleCount).enumerated()), id: \.offset) { _, record in
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(record.title).lineLimit(1)
                    Text(record.clipMetadata?.coverage ?? "").font(.caption).foregroundStyle(.secondary)
                    if let source = record.clipMetadata?.sourceURL {
                        Text(source.absoluteString).font(.caption).lineLimit(1)
                    }
                    if #available(macOS 27.3, *) {
                        Button("Open", intent: openIntent(record))
                    }
                }
            }
        }
        .padding(Theme.Spacing.xl)
    }

    @available(macOS 27.3, *)
    private func openIntent(_ record: SiriRecord) -> SiriOpenClipIntent {
        let intent = SiriOpenClipIntent()
        intent.target = SiriClipEntity(record: record, scope: scope)
        return intent
    }
}
