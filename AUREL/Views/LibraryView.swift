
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
                collectionHeader

                smartShuffleCard

                searchField

                trackSection

                historySection
            }
            .padding(.horizontal, 22)
            .padding(.top, 28)
            .padding(.bottom, 30)
        }
    }

    // MARK: - Collection header

    private var collectionHeader: some View {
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
    }

    // MARK: - Smart Shuffle

    private var smartShuffleCard: some View {
        Button {
            player.toggleSmartShuffle()
        } label: {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 13)
                    .fill(
                        player.smartShuffleEnabled
                        ? AurelTheme.accent.opacity(0.2)
                        : Color.white.opacity(0.06)
                    )
                    .frame(width: 46, height: 46)
                    .overlay {
                        Image(systemName: "shuffle")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(
                                player.smartShuffleEnabled
                                ? AurelTheme.accent
                                : AurelTheme.muted
                            )
                    }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Smart Shuffle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)

                    Text(
                        player.smartShuffleEnabled
                        ? "Умное перемешивание включено"
                        : "Меньше повторов, больше разнообразия"
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(AurelTheme.muted)
                    .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(
                    systemName: player.smartShuffleEnabled
                    ? "checkmark.circle.fill"
                    : "circle"
                )
                .font(.system(size: 20))
                .foregroundStyle(
                    player.smartShuffleEnabled
                    ? AurelTheme.accent
                    : AurelTheme.muted
                )
            }
            .padding(14)
            .background(
                player.smartShuffleEnabled
                ? AurelTheme.accent.opacity(0.09)
                : Color.white.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 18)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18)
                    .stroke(
                        player.smartShuffleEnabled
                        ? AurelTheme.accent.opacity(0.35)
                        : Color.white.opacity(0.06),
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Search

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(AurelTheme.muted)

            TextField("Поиск по библиотеке", text: $query)
                .foregroundStyle(.white)
        }
        .padding(14)
        .background(
            Color.white.opacity(0.055),
            in: RoundedRectangle(cornerRadius: 16)
        )
    }

    // MARK: - Tracks

    private var trackSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Треки")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer()

                Text("\(library.tracks.count) файлов")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AurelTheme.muted)
            }

            if filtered.isEmpty {
                ContentUnavailableView(
                    "Библиотека пока пуста",
                    systemImage: "music.note.list",
                    description: Text(
                        "Нажми + вверху и добавь аудиофайлы через приложение Files."
                    )
                )
                .padding(.top, 20)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(filtered) { track in
                        Button {
                            player.play(track, from: filtered)
                        } label: {
                            TrackRow(
                                track: track,
                                isCurrent: player.currentTrack?.id == track.id
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Playback history

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Недавно прослушано")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)

                    Text("Последние запуски композиций")
                        .font(.system(size: 11))
                        .foregroundStyle(AurelTheme.muted)
                }

                Spacer()

                if !player.playbackHistory.isEmpty {
                    Button("Очистить") {
                        player.clearPlaybackHistory()
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AurelTheme.accent)
                }
            }

            if player.playbackHistory.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 22))
                        .foregroundStyle(AurelTheme.muted)

                    Text("Здесь появятся композиции, которые ты слушал.")
                        .font(.system(size: 12))
                        .foregroundStyle(AurelTheme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(
                    Color.white.opacity(0.035),
                    in: RoundedRectangle(cornerRadius: 16)
                )
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(player.playbackHistory.prefix(8)) { entry in
                        historyRow(entry)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func historyRow(_ entry: PlaybackHistoryEntry) -> some View {
        let matchingTrack = library.tracks.first {
            $0.id == entry.trackID
        }

        Button {
            if let matchingTrack {
                player.play(matchingTrack, from: library.tracks)
            }
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 11)
                    .fill(Color.white.opacity(0.055))
                    .frame(width: 42, height: 42)
                    .overlay {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(AurelTheme.accent)
                    }

                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(entry.artist)
                        .font(.system(size: 11))
                        .foregroundStyle(AurelTheme.muted)
                        .lineLimit(1)
                }

                Spacer()

                Text(playedTime(entry.playedAt))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(AurelTheme.muted)

                Image(systemName: "play.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(
                        matchingTrack == nil
                        ? AurelTheme.muted.opacity(0.4)
                        : AurelTheme.accent
                    )
            }
            .padding(10)
            .background(
                Color.white.opacity(0.035),
                in: RoundedRectangle(cornerRadius: 15)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(matchingTrack == nil)
        .opacity(matchingTrack == nil ? 0.5 : 1)
    }

    private func playedTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

// MARK: - Track row

struct TrackRow: View {
    let track: Track
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 13) {
            RoundedRectangle(cornerRadius: 12)
                .fill(
                    LinearGradient(
                        colors: [
                            AurelTheme.accent.opacity(0.35),
                            .white.opacity(0.04)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 52, height: 52)
                .overlay {
                    Image(systemName: "waveform")
                        .foregroundStyle(AurelTheme.accent)
                }

            VStack(alignment: .leading, spacing: 4) {
                Text(track.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text("\(track.artist)  ·  \(track.fileExtension)")
                    .font(.system(size: 11))
                    .foregroundStyle(AurelTheme.muted)
                    .lineLimit(1)
            }

            Spacer()

            if isCurrent {
                Image(systemName: "speaker.wave.2.fill")
                    .foregroundStyle(AurelTheme.accent)
            } else {
                Image(systemName: "play.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(AurelTheme.muted)
            }
        }
        .padding(10)
        .background(
            Color.white.opacity(isCurrent ? 0.075 : 0.035),
            in: RoundedRectangle(cornerRadius: 16)
        )
    }
}
