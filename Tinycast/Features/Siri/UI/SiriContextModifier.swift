import AppIntents
import SwiftUI

private struct SiriContextModifier: ViewModifier {
    @Environment(SiriCoordinator.self) private var siri
    let record: SiriRecord?

    func body(content: Content) -> some View {
        if #available(macOS 27.3, *) {
            content.appEntityIdentifier(identifier)
        } else {
            content
        }
    }

    private var identifier: EntityIdentifier? {
        guard let record, siri.allows(record.kind.category) else { return nil }
        let id = record.scopedID(bundleIdentifier: siri.bundleIdentifier)
        switch record.kind {
        case .note: return EntityIdentifier(for: SiriNoteEntity.self, identifier: id)
        case .clip:
            guard let metadata = record.clipMetadata,
                siri.settings.allowsClip(collection: metadata.collection)
            else { return nil }
            return EntityIdentifier(for: SiriClipEntity.self, identifier: id)
        case .recording: return EntityIdentifier(for: SiriRecordingEntity.self, identifier: id)
        case .application, .quicklink, .windowLayout, .appleShortcut: return nil
        }
    }
}

extension View {
    func siriContext(record: SiriRecord?) -> some View {
        modifier(SiriContextModifier(record: record))
    }
}
