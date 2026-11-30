import SwiftUI

struct SiriResultView: View {
    let message: String
    let title: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            if let title { Text(title).font(.headline).lineLimit(3) }
            Text(message)
        }
        .padding(Theme.Spacing.xl)
    }
}

struct SiriSearchResultView: View {
    let titles: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Found \(titles.count) items in My Launcher").font(.headline)
            ForEach(Array(titles.prefix(5).enumerated()), id: \.offset) { _, title in
                Text(title).lineLimit(1)
            }
        }
        .padding(Theme.Spacing.xl)
    }
}
