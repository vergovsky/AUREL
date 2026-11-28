
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @EnvironmentObject private var library: MusicLibrary
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var selectedTab = 0
    @State private var showingImporter = false

    private var isRegularWidth: Bool {
        horizontalSizeClass == .regular
    }

    var body: some View {
        ZStack {
            AurelBackground()

            VStack(spacing: 0) {
                header

                TabView(selection: $selectedTab) {
                    LibraryView()
                        .tabItem {
                            Label("Библиотека", systemImage: "square.stack")
                        }
                        .tag(0)

                    QueueView()
                        .tabItem {
                            Label(
                                "Очередь",
                                systemImage: "text.line.first.and.arrowtriangle.forward"
                            )
                        }
                        .tag(1)

                    AudioLabView()
                        .tabItem {
                            Label("Audio Lab", systemImage: "slider.horizontal.3")
                        }
                        .tag(2)

                    VisualView()
                        .tabItem {
                            Label("Visual", systemImage: "waveform.path")
                        }
                        .tag(3)
                }
                .tint(AurelTheme.accent)

                if player.currentTrack != nil {
                    MiniPlayerView()
                        .frame(maxWidth: isRegularWidth ? 900 : .infinity)
                        .padding(.horizontal, isRegularWidth ? 34 : 14)
                        .padding(.bottom, 6)
                }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [
                .audio,
                .mp3,
                .mpeg4Audio,
                .wav
            ],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                library.importFiles(urls)

            case .failure(let error):
                print("AUREL import error: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("AUREL")
                    .font(.system(size: 26, weight: .black, design: .rounded))
                    .tracking(4)

                Text("HEAR IT YOUR WAY")
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(2.4)
                    .foregroundStyle(AurelTheme.muted)
            }

            Spacer()

            Button {
                showingImporter = true
            } label: {
                Label(
                    isRegularWidth ? "Импортировать" : "",
                    systemImage: "plus"
                )
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AurelTheme.accent)
                .padding(12)
                .background(
                    .white.opacity(0.06),
                    in: Capsule()
                )
            }
            .accessibilityLabel("Импортировать музыку")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, isRegularWidth ? 34 : 22)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }
}

// MARK: - Background

struct AurelBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.055, green: 0.06, blue: 0.07),
                Color(red: 0.025, green: 0.027, blue: 0.032)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}
