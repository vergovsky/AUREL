import Foundation
import UniformTypeIdentifiers

@MainActor
final class MusicLibrary: ObservableObject {
    @Published private(set) var tracks: [Track] = []

    // Security-scoped URLs are retained for the active app session.
    private var accessURLs: [URL] = []

    func importFiles(_ urls: [URL]) {
        for url in urls {
            guard url.startAccessingSecurityScopedResource() else { continue }
            accessURLs.append(url)
            let ext = url.pathExtension.lowercased()
            let supportedForPrototype = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "caf"]
            guard supportedForPrototype.contains(ext) else { continue }
            guard !tracks.contains(where: { $0.url == url }) else { continue }
            tracks.append(Track(url: url))
        }
    }

    func remove(_ track: Track) {
        tracks.removeAll { $0.id == track.id }
    }
}
