import Foundation

enum RetiredCaptureFeaturesMigration {
    static func run(defaults: UserDefaults = .standard) {
        for key in ["siriShareClips", "siriShareRecordings", "siriShareAllClipCollections",
                    "siriClipCollections", "siriIndexClipBody"] {
            defaults.removeObject(forKey: key)
        }
    }
}
