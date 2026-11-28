import Foundation

struct PlaybackHistoryEntry: Identifiable, Codable, Hashable {
    let id: UUID
    let trackID: UUID
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let playedAt: Date

    init(track: Track, playedAt: Date = Date()) {
        id = UUID()
        trackID = track.id
        title = track.title
        artist = track.artist
        album = track.album
        duration = track.duration
        self.playedAt = playedAt
    }
}

@MainActor
final class PlaybackHistoryStore {

    private(set) var entries: [PlaybackHistoryEntry] = []

    private let maximumEntries = 100
    private let storageURL: URL

    init() {
        let fileManager = FileManager.default

        let baseURL = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? fileManager.temporaryDirectory

        let directory = baseURL.appendingPathComponent(
            "AUREL",
            isDirectory: true
        )

        storageURL = directory.appendingPathComponent(
            "playback-history.json"
        )

        try? fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        restore()
    }

    func record(_ track: Track) {
        let entry = PlaybackHistoryEntry(track: track)

        entries.insert(entry, at: 0)

        if entries.count > maximumEntries {
            entries = Array(entries.prefix(maximumEntries))
        }

        save()
    }

    func clear() {
        entries.removeAll()
        save()
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(entries)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            print(
                "AUREL: Не удалось сохранить историю: \(error.localizedDescription)"
            )
        }
    }

    private func restore() {
        guard
            let data = try? Data(contentsOf: storageURL),
            let restored = try? JSONDecoder().decode(
                [PlaybackHistoryEntry].self,
                from: data
            )
        else {
            return
        }

        entries = Array(restored.prefix(maximumEntries))
    }
}