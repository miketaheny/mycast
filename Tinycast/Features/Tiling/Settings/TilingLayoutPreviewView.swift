// Portions adapted from Spaceman (MIT): https://github.com/anomalyco/spaceman/blob/dev/LICENSE
import SwiftUI

/// Live interactive miniature preview for Dwindle vs Columns, inner/outer gaps, and wide-display caps.
struct TilingLayoutPreviewView: View {
    let mode: TilingLayoutMode
    let spacing: TilingSpacing
    let showSingleWindowCap: Bool

    private static let sampleBounds = CGRect(x: 0, y: 0, width: 1600, height: 1000)

    var body: some View {
        GeometryReader { geo in
            let previewSize = geo.size
            let scaleX = previewSize.width / Self.sampleBounds.width
            let scaleY = previewSize.height / Self.sampleBounds.height
            let rects = computedSampleRects()

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .fill(Theme.Colors.cardFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                            .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))

                ForEach(Array(rects.enumerated()), id: \.offset) { index, rect in
                    RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
                        .fill(index == 0 ? Theme.Colors.primaryAction.opacity(0.28) : Theme.Colors.controlSurface)
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
                                .strokeBorder(
                                    index == 0 ? Theme.Colors.primaryAction.opacity(0.65) : Theme.Colors.border,
                                    lineWidth: 1))
                        .overlay {
                            Text(verbatim: "\(index + 1)")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.Colors.textPrimary)
                        }
                        .frame(
                            width: max(8, rect.width * scaleX),
                            height: max(8, rect.height * scaleY))
                        .offset(x: rect.minX * scaleX, y: rect.minY * scaleY)
                }
            }
        }
        .frame(height: 112)
        .accessibilityHidden(true)
    }

    private func computedSampleRects() -> [CGRect] {
        var tree = TilingLayoutTree()
        let count = showSingleWindowCap ? 1 : 4
        var lastSlot: TilingSlotID?
        for i in 1...count {
            let slot = TilingSlotID(rawValue: UInt64(i))
            tree.insert(
                slot, mode: mode, anchor: lastSlot,
                displayBounds: Self.sampleBounds, spacing: spacing)
            lastSlot = slot
        }
        let result = tree.layoutFrames(in: Self.sampleBounds, spacing: spacing)
        return tree.slots.compactMap { result.frames[$0] }
    }
}
