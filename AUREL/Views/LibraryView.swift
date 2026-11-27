import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: AudioPlayer
    @State private var query = ""

    private var filtered: [Track] {
        guard !query.isEmpty else { return library.tracks }
        return library.tracks.filter {
            $0.title.localizedCaseInsensitiveContains(query) ||
            $0.artist.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("YOUR COLLECTION")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(2.2)
                        .foregroundStyle(AurelTheme.accent)
                    Text("Музыка.\nБез компромиссов.")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(AurelTheme.muted)
                    TextField("Поиск по библиотеке", text: $query)
                        .foregroundStyle(.white)
                }
                .padding(14)
                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16))

                HStack {
                    Text("Треки")
                        .font(.system(size: 20, weight: .semibold))
                    Spacer()
                    Text("\(library.tracks.count) файлов")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AurelTheme.muted)
                }

                if filtered.isEmpty {
                    ContentUnavailableView("Библиотека пока пуста",
                        systemImage: "music.note.list",
                        description: Text("Нажми + вверху и добавь аудиофайлы через приложение Files."))
                        .padding(.top, 30)
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(filtered) { track in
                            Button { player.play(track, from: filtered) } label: {
                                TrackRow(track: track, isCurrent: player.currentTrack?.id == track.id)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
    }
}

struct TrackRow: View {
    let track: Track
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 13) {
            RoundedRectangle(cornerRadius: 12)
                .fill(LinearGradient(colors: [AurelTheme.accent.opacity(0.35), .white.opacity(0.04)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 52, height: 52)
                .overlay(Image(systemName: "waveform").foregroundStyle(AurelTheme.accent))
            VStack(alignment: .leading, spacing: 4) {
                Text(track.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text("\(track.artist)  ·  \(track.fileExtension)")
                    .font(.system(size: 11)).foregroundStyle(AurelTheme.muted).lineLimit(1)
            }
            Spacer()
            if isCurrent {
                Image(systemName: "speaker.wave.2.fill").foregroundStyle(AurelTheme.accent)
            } else {
                Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(AurelTheme.muted)
            }
        }
        .padding(10)
        .background(.white.opacity(isCurrent ? 0.075 : 0.035), in: RoundedRectangle(cornerRadius: 16))
    }
}
