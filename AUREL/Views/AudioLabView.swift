import SwiftUI

struct AudioLabView: View {
    @EnvironmentObject private var player: AudioPlayer
    @State private var selectedPreset = "Custom"
    private let frequencies = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("AUREL AUDIO LAB").font(.system(size: 10, weight: .bold)).tracking(2).foregroundStyle(AurelTheme.accent)
                    Text("Форма твоего\nзвучания").font(.system(size: 32, weight: .bold, design: .rounded))
                    Text("10-полосный EQ с обработкой в аудиодвижке.")
                        .font(.system(size: 12)).foregroundStyle(AurelTheme.muted)
                }

                HStack {
                    Text("Профиль звучания").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Menu {
                        Button("Neutral") { applyPreset("Neutral") }
                        Button("Warm") { applyPreset("Warm") }
                        Button("Bass") { applyPreset("Bass") }
                        Button("Vocal") { applyPreset("Vocal") }
                        Button("Flat / Reset") { applyPreset("Neutral") }
                    } label: {
                        Label(selectedPreset, systemImage: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AurelTheme.accent)
                    }
                }
                .padding(15)
                .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16))

                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("GRAPHIC EQUALIZER").font(.system(size: 10, weight: .bold)).tracking(1.8)
                        Spacer()
                        Text("±12 dB").font(.system(size: 9, weight: .bold)).foregroundStyle(AurelTheme.accent)
                    }
                    ViewThatFits(in: .horizontal) {
                        eqSliders(verticalHeight: 180)
                        eqSliders(verticalHeight: 145)
                    }
                    Button("Сбросить настройки") { applyPreset("Neutral") }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AurelTheme.accent)
                        .padding(.top, 8)
                }
                .padding(16)
                .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 20))

                Text("Эквалайзер применяется к воспроизведению через AVAudioEngine. Поддержка конкретных форматов зависит от системного декодера.")
                    .font(.system(size: 11)).foregroundStyle(AurelTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
            .padding(22)
        }
    }

    private func eqSliders(verticalHeight: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 8) {
            ForEach(player.equalizerGains.indices, id: \.self) { index in
                VStack(spacing: 9) {
                    Text(String(format: "%.0f", player.equalizerGains[index]))
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundStyle(AurelTheme.muted)
                    Slider(value: Binding(
                        get: { Double(player.equalizerGains[index]) },
                        set: { player.setEQGain(Float($0), at: index) }
                    ), in: -12...12, step: 0.5)
                    .tint(AurelTheme.accent)
                    .rotationEffect(.degrees(-90))
                    .frame(width: 28, height: verticalHeight)
                    Text(frequencies[index])
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(AurelTheme.muted)
                        .fixedSize()
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func applyPreset(_ name: String) {
        selectedPreset = name
        let values: [Float]
        switch name {
        case "Warm": values = [3, 2.5, 2, 1, 0, -0.5, -1, -1, 0, 1]
        case "Bass": values = [5, 4, 3, 1, 0, 0, 0, 0, 0, 0]
        case "Vocal": values = [-2, -1, 0, 1, 2, 3, 2, 1, 0, -1]
        default: values = Array(repeating: 0, count: 10)
        }
        player.equalizerGains = values
    }
}
