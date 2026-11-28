
import Foundation
import Combine

@MainActor
final class MusicLibrary: ObservableObject {
    @Published private(set) var tracks: [Track] = []

    private struct StoredTrack: Codable {
        let id: UUID
        let bookmark: Data
        let title: String
        let artist: String
        let album: String
        let duration: TimeInterval
    }

    private var accessURLs: [URL] = []
    private var bookmarks: [UUID: Data] = [:]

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

        storageURL = directory.appendingPathComponent("library.json")

        try? fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        restoreLibrary()
    }

    // MARK: - Import

    func importFiles(_ urls: [URL]) {
        let supportedExtensions: Set<String> = [
            "mp3", "m4a", "aac", "wav",
            "aif", "aiff", "caf"
        ]

        for url in urls {
            let ext = url.pathExtension.lowercased()

            guard supportedExtensions.contains(ext) else {
                continue
            }

            let standardizedURL = url.standardizedFileURL

            guard !tracks.contains(where: {
                $0.url.standardizedFileURL == standardizedURL
            }) else {
                continue
            }

            let didStartAccessing =
                url.startAccessingSecurityScopedResource()

            do {
                let bookmark = try url.bookmarkData(
                    options: [],
                    includingResourceValuesForKeys: nil,
                    relativeTo: nil
                )

                let track = Track(url: url)

                tracks.append(track)
                bookmarks[track.id] = bookmark

                if didStartAccessing {
                    accessURLs.append(url)
                }

            } catch {
                if didStartAccessing {
                    url.stopAccessingSecurityScopedResource()
                }

                print(
                    "AUREL: Не удалось сохранить ссылку на файл: \(error)"
                )
            }
        }

        saveLibrary()
    }

    // MARK: - Remove

    func remove(_ track: Track) {
        tracks.removeAll { $0.id == track.id }
        bookmarks.removeValue(forKey: track.id)

        if let index = accessURLs.firstIndex(of: track.url) {
            let url = accessURLs.remove(at: index)
            url.stopAccessingSecurityScopedResource()
        }

        saveLibrary()
    }

    // MARK: - Persistence

    private func saveLibrary() {
        let entries = tracks.compactMap { track -> StoredTrack? in
            guard let bookmark = bookmarks[track.id] else {
                return nil
            }

            return StoredTrack(
                id: track.id,
                bookmark: bookmark,
                title: track.title,
                artist: track.artist,
                album: track.album,
                duration: track.duration
            )
        }

        do {
            let data = try JSONEncoder().encode(entries)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            print("AUREL: Ошибка сохранения библиотеки: \(error)")
        }
    }

    private func restoreLibrary() {
        guard
            let data = try? Data(contentsOf: storageURL),
            let entries = try? JSONDecoder().decode(
                [StoredTrack].self,
                from: data
            )
        else {
            return
        }

        for entry in entries {
            var isStale = false

            do {
                let url = try URL(
                    resolvingBookmarkData: entry.bookmark,
                    options: [],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                )

                let didStartAccessing =
                    url.startAccessingSecurityScopedResource()

                if didStartAccessing {
                    accessURLs.append(url)
                }

                bookmarks[entry.id] = entry.bookmark

                if isStale {
                    if let refreshedBookmark = try? url.bookmarkData(
                        options: [],
                        includingResourceValuesForKeys: nil,
                        relativeTo: nil
                    ) {
                        bookmarks[entry.id] = refreshedBookmark
                    }
                }

                let track = Track(
                    id: entry.id,
                    url: url,
                    title: entry.title,
                    artist: entry.artist,
                    album: entry.album,
                    duration: entry.duration
                )

                tracks.append(track)

            } catch {
                print(
                    "AUREL: Не удалось восстановить файл \(entry.title): \(error)"
                )
            }
        }
    }
}
