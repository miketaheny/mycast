import Foundation

@main
struct RetiredCaptureMigrationTests {
    static func main() {
        let suite = "capture-migration." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "siriShareClips")
        defaults.set(["Research"], forKey: "siriClipCollections")
        defaults.set(true, forKey: "siriShareRecordings")
        defaults.set(true, forKey: "siriShareNotes")
        defaults.set("Retained", forKey: "notesActiveFileName")
        RetiredCaptureFeaturesMigration.run(defaults: defaults)
        precondition(defaults.object(forKey: "siriShareClips") == nil)
        precondition(defaults.object(forKey: "siriClipCollections") == nil)
        precondition(defaults.object(forKey: "siriShareRecordings") == nil)
        precondition(defaults.bool(forKey: "siriShareNotes"))
        precondition(defaults.string(forKey: "notesActiveFileName") == "Retained")
        RetiredCaptureFeaturesMigration.run(defaults: defaults)
        precondition(defaults.string(forKey: "notesActiveFileName") == "Retained")
        print("Retired capture preference migration passed")
    }
}
