import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedTab = 0
    @State private var showingImporter = false

    var body: some View {
        ZStack {
            AurelBackground()
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("AUREL").font(.system(size: 26, weight: .black, design: .rounded)).tracking(4)
                        Text("HEAR IT YOUR WAY").font(.system(size: 9, weight: .semibold)).tracking(2.4).foregroundStyle(AurelTheme.muted)
                    }
                    Spacer()
                    Button { showingImporter = true } label: {
                        Label(horizontalSizeClass == .regular ? "Импортировать" : "", systemImage: "plus")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AurelTheme.accent)
                            .padding(12)
                            .background(.white.opacity(0.06), in: Capsule())
                    }
                }
                .padding(.horizontal, horizontalSizeClass == .regular ? 34 : 22)
                .padding(.top, 14)

                TabView(selection: $selectedTab) {
                    LibraryView().tabItem { Label("Библиотека", systemImage: "square.stack") }.tag(0)
                    AudioLabView().tabItem { Label("Audio Lab", systemImage: "slider.horizontal.3") }.tag(1)
                    VisualView().tabItem { Label("Visual", systemImage: "waveform.path") }.tag(2)
                }
                .tint(AurelTheme.accent)

                if player.currentTrack != nil {
                    MiniPlayerView()
                        .frame(maxWidth: horizontalSizeClass == .regular ? 900 : .infinity)
                        .padding(.horizontal, horizontalSizeClass == .regular ? 34 : 14)
                        .padding(.bottom, 6)
                }
            }
        }
        .fileImporter(isPresented: $showingImporter,
                      allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { library.importFiles(urls) }
        }
    }
}

struct AurelBackground: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.055, green: 0.06, blue: 0.07),
                                Color(red: 0.025, green: 0.027, blue: 0.032)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
        .ignoresSafeArea()
    }
}
