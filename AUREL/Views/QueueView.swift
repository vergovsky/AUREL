
import SwiftUI

struct QueueView: View {
    @EnvironmentObject private var player: AudioPlayer

    var body: some View {
        NavigationStack {
            Group {
                if player.queueTracks.isEmpty {
                    emptyState
                } else {
                    queueList
                }
            }
            .background(AurelBackground())
            .navigationTitle("Очередь")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    EditButton()
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Очистить") {
                        player.clearQueue()
                    }
                    .disabled(player.queueTracks.isEmpty)
                    .foregroundStyle(AurelTheme.accent)
                }
            }
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .tint(AurelTheme.accent)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "text.line.first.and.arrowtriangle.forward")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(AurelTheme.accent)

            Text("Очередь пуста")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)

            Text("Добавляй композиции из библиотеки")
                .font(.system(size: 13))
                .foregroundStyle(AurelTheme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var queueList: some View {
        List {
            Section {
                ForEach(player.queueTracks) { track in
                    let index = player.queueTracks.firstIndex {
                        $0.id == track.id
                    } ?? 0

                    QueueTrackRow(
                        track: track,
                        index: index,
                        isCurrent: player.currentTrack?.id == track.id
                    )
                    .listRowBackground(Color.white.opacity(0.035))
                }
                .onMove(perform: player.moveQueueItem)
                .onDelete { offsets in
                    for index in offsets.sorted(by: >) {
                        player.removeFromQueue(at: index)
                    }
                }
            } header: {
                Text("ТРЕКИ · \(player.queueTracks.count)")
                    .foregroundStyle(AurelTheme.muted)
            }
        }
        .scrollContentBackground(.hidden)
        .listStyle(.insetGrouped)
    }
}

private struct QueueTrackRow: View {
    @EnvironmentObject private var player: AudioPlayer

    let track: Track
    let index: Int
    let isCurrent: Bool

    var body: some View {
        Button {
            player.playQueueItem(at: index)
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 9)
                    .fill(
                        isCurrent
                        ? AurelTheme.accent.opacity(0.2)
                        : Color.white.opacity(0.06)
                    )
                    .frame(width: 42, height: 42)
                    .overlay {
                        Image(systemName: isCurrent
                              ? (player.isPlaying ? "waveform" : "pause.fill")
                              : "music.note")
                            .foregroundStyle(
                                isCurrent ? AurelTheme.accent : AurelTheme.muted
                            )
                    }

                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isCurrent ? AurelTheme.accent : .white)
                        .lineLimit(1)

                    Text(track.artist)
                        .font(.system(size: 11))
                        .foregroundStyle(AurelTheme.muted)
                        .lineLimit(1)
                }

                Spacer()

                if isCurrent {
                    Text("ИГРАЕТ")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(1)
                        .foregroundStyle(AurelTheme.accent)
                } else {
                    Text(timeString(track.duration))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AurelTheme.muted)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                player.playQueueItem(at: index)
            } label: {
                Label("Воспроизвести", systemImage: "play.fill")
            }

            Button {
                player.playNext(track)
            } label: {
                Label("Играть следующим", systemImage: "text.insert")
            }

            Button(role: .destructive) {
                player.removeFromQueue(at: index)
            } label: {
                Label("Удалить из очереди", systemImage: "trash")
            }
        }
    }

    private func timeString(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "--:--" }

        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
