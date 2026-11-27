import SwiftUI

struct MiniPlayerView: View {
    @EnvironmentObject private var player: AudioPlayer

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 9)
                .fill(AurelTheme.accent.opacity(0.18))
                .frame(width: 38, height: 38)
                .overlay(Image(systemName: "waveform").foregroundStyle(AurelTheme.accent))
            VStack(alignment: .leading, spacing: 2) {
                Text(player.currentTrack?.title ?? "—")
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(player.currentTrack?.artist ?? "")
                    .font(.system(size: 10)).foregroundStyle(AurelTheme.muted)
            }
            Spacer()
            Button { player.previous() } label: { Image(systemName: "backward.fill") }
            Button { player.togglePlayback() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(AurelTheme.accent)
                    .frame(width: 34, height: 34)
            }
            Button { player.next() } label: { Image(systemName: "forward.fill") }
        }
        .foregroundStyle(.white)
        .padding(10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(.white.opacity(0.08)))
    }
}
