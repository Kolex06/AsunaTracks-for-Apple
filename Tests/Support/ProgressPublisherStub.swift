import Foundation

/// Tests never overwrite the installed app's real widget snapshots or reload its timelines.
enum ProgressPublisher {
    static var lastEntries: [ListEntry] = []
    static var clearCount = 0
    static func publish(entries: [ListEntry], user: User?) { lastEntries = entries }
    static func clear() { lastEntries = []; clearCount += 1 }
}
