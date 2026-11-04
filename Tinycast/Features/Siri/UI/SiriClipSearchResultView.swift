import SwiftUI

struct SiriClipSearchResultView: View {
    let records: [SiriRecord]
    let total: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Found \(total) saved clips").font(.headline)
            if total > records.count {
                Text("Showing the first \(records.count) results. Narrow the search for more.")
            }
            ForEach(Array(records.prefix(5).enumerated()), id: \.offset) { _, record in
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(record.title).lineLimit(1)
                    Text(record.clipMetadata?.coverage ?? "").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(Theme.Spacing.xl)
    }
}
