import AppIntents
import CoreSpotlight
import UniformTypeIdentifiers

struct SiriNoteEntity: IndexedEntity {
    #if SIRI_AI_PREVIEW
    @available(macOS 27.3, *)
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    #endif
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Note"
    static let defaultQuery = SiriNoteQuery()
    let id: String
    @Property(title: "Title") var title: String
    private let indexedText: String

    init(record: SiriRecord, scope: String, indexContent: Bool = false) {
        id = record.scopedID(bundleIdentifier: scope)
        indexedText = indexContent ? record.text : ""
        title = record.title
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = title
        attributes.textContent = indexedText
        return attributes
    }
}

struct SiriNoteQuery: EntityStringQuery {
    @Dependency private var siri: SiriCoordinator

    func entities(for identifiers: [String]) async throws -> [SiriNoteEntity] {
        try await siri.records(kind: .note, identifiers: identifiers).map {
            SiriNoteEntity(record: $0, scope: siri.bundleIdentifier)
        }
    }

    func entities(matching string: String) async throws -> [SiriNoteEntity] {
        try await siri.records(kind: .note, matching: string).map {
            SiriNoteEntity(record: $0, scope: siri.bundleIdentifier)
        }
    }

    func suggestedEntities() async throws -> [SiriNoteEntity] {
        []
    }
}

struct SiriApplicationEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Application"
    static let defaultQuery = SiriApplicationQuery()
    let id: String
    @Property(title: "Title") var title: String
    @Property(title: "Location") var location: String
    private let indexedText: String

    init(record: SiriRecord, scope: String, indexContent: Bool = false) {
        id = record.scopedID(bundleIdentifier: scope)
        indexedText = indexContent ? record.text : ""
        title = record.title
        location = record.id
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(location)")
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = title
        attributes.contentDescription = location
        attributes.textContent = indexedText
        return attributes
    }
}

struct SiriApplicationQuery: EntityStringQuery {
    @Dependency private var siri: SiriCoordinator

    func entities(for identifiers: [String]) async throws -> [SiriApplicationEntity] {
        try await siri.records(kind: .application, identifiers: identifiers).map {
            SiriApplicationEntity(record: $0, scope: siri.bundleIdentifier)
        }
    }

    func entities(matching string: String) async throws -> [SiriApplicationEntity] {
        try await siri.records(kind: .application, matching: string).map {
            SiriApplicationEntity(record: $0, scope: siri.bundleIdentifier)
        }
    }

    func suggestedEntities() async throws -> [SiriApplicationEntity] {
        []
    }
}

struct SiriQuicklinkEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Quicklink"
    static let defaultQuery = SiriQuicklinkQuery()
    let id: String
    @Property(title: "Title") var title: String
    private let indexedText: String

    init(record: SiriRecord, scope: String, indexContent: Bool = false) {
        id = record.scopedID(bundleIdentifier: scope)
        indexedText = indexContent ? record.text : ""
        title = record.title
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = title
        attributes.textContent = indexedText
        return attributes
    }
}

struct SiriQuicklinkQuery: EntityStringQuery {
    @Dependency private var siri: SiriCoordinator

    func entities(for identifiers: [String]) async throws -> [SiriQuicklinkEntity] {
        try await siri.records(kind: .quicklink, identifiers: identifiers).map {
            SiriQuicklinkEntity(record: $0, scope: siri.bundleIdentifier)
        }
    }

    func entities(matching string: String) async throws -> [SiriQuicklinkEntity] {
        try await siri.records(kind: .quicklink, matching: string).map {
            SiriQuicklinkEntity(record: $0, scope: siri.bundleIdentifier)
        }
    }

    func suggestedEntities() async throws -> [SiriQuicklinkEntity] {
        []
    }
}

struct SiriWindowLayoutEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Window Layout"
    static let defaultQuery = SiriWindowLayoutQuery()
    let id: String
    @Property(title: "Title") var title: String
    private let indexedText: String

    init(record: SiriRecord, scope: String, indexContent: Bool = false) {
        id = record.scopedID(bundleIdentifier: scope)
        indexedText = indexContent ? record.text : ""
        title = record.title
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = title
        attributes.textContent = indexedText
        return attributes
    }
}

struct SiriWindowLayoutQuery: EntityStringQuery {
    @Dependency private var siri: SiriCoordinator

    func entities(for identifiers: [String]) async throws -> [SiriWindowLayoutEntity] {
        try await siri.records(kind: .windowLayout, identifiers: identifiers).map {
            SiriWindowLayoutEntity(record: $0, scope: siri.bundleIdentifier)
        }
    }

    func entities(matching string: String) async throws -> [SiriWindowLayoutEntity] {
        try await siri.records(kind: .windowLayout, matching: string).map {
            SiriWindowLayoutEntity(record: $0, scope: siri.bundleIdentifier)
        }
    }

    func suggestedEntities() async throws -> [SiriWindowLayoutEntity] {
        []
    }
}

struct SiriAppleShortcutEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Apple Shortcut"
    static let defaultQuery = SiriAppleShortcutQuery()
    let id: String
    @Property(title: "Title") var title: String
    private let indexedText: String

    init(record: SiriRecord, scope: String, indexContent: Bool = false) {
        id = record.scopedID(bundleIdentifier: scope)
        indexedText = indexContent ? record.text : ""
        title = record.title
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = title
        attributes.textContent = indexedText
        return attributes
    }
}

struct SiriAppleShortcutQuery: EntityStringQuery {
    @Dependency private var siri: SiriCoordinator

    func entities(for identifiers: [String]) async throws -> [SiriAppleShortcutEntity] {
        try await siri.records(kind: .appleShortcut, identifiers: identifiers).map {
            SiriAppleShortcutEntity(record: $0, scope: siri.bundleIdentifier)
        }
    }

    func entities(matching string: String) async throws -> [SiriAppleShortcutEntity] {
        try await siri.records(kind: .appleShortcut, matching: string).map {
            SiriAppleShortcutEntity(record: $0, scope: siri.bundleIdentifier)
        }
    }

    func suggestedEntities() async throws -> [SiriAppleShortcutEntity] {
        []
    }
}
