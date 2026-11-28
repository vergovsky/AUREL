
import SwiftUI

struct AudioLabView: View {
    @EnvironmentObject private var player: AudioPlayer

    @State private var selectedPreset = "Custom"

    private let frequencies = [
        "32", "64", "125", "250", "500",
        "1k", "2k", "4k", "8k", "16k"
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {

                // MARK: - Header

                VStack(alignment: .leading, spacing: 6) {
                    Text("AUREL AUDIO LAB")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(2)
                        .foregroundStyle(AurelTheme.accent)

                    Text("Форма твоего\nзвучания")
                        .font(.system(size: 32, weight: .bold, design: .rounded))

                    Text("Инструменты настройки и обработки звука.")
                        .font(.system(size: 12))
                        .foregroundStyle(AurelTheme.muted)
                }

                // MARK: - Presets

                HStack {
                    Text("Профиль звучания")
                        .font(.system(size: 13, weight: .semibold))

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
                .background(
                    .white.opacity(0.05),
                    in: RoundedRectangle(cornerRadius: 16)
                )

                // MARK: - Equalizer

                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("GRAPHIC EQUALIZER")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.8)

                        Spacer()

                        Text("±12 dB")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(AurelTheme.accent)
                    }

                    ViewThatFits(in: .horizontal) {
                        eqSliders(verticalHeight: 180)
                        eqSliders(verticalHeight: 145)
                    }

                    Button("Сбросить настройки") {
                        applyPreset("Neutral")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AurelTheme.accent)
                    .padding(.top, 8)
                }
                .padding(16)
                .background(
                    .white.opacity(0.045),
                    in: RoundedRectangle(cornerRadius: 20)
                )

                // MARK: - Playback Transitions

                transitionPanel

                // MARK: - Normalization

                normalizationPanel

                // MARK: - Information

                Text(
                    "Эквалайзер применяется к воспроизведению через AVAudioEngine. " +
                    "Нормализация использует локальный анализ RMS и пикового уровня."
                )
                .font(.system(size: 11))
                .foregroundStyle(AurelTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
            .padding(22)
        }
    }

    // MARK: - Playback Transitions

    private var transitionPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("PLAYBACK TRANSITIONS")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.5)

                Text("Переходы между треками")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
            }

            Divider()
                .overlay(.white.opacity(0.08))

            Toggle(
                isOn: Binding(
                    get: { player.gaplessEnabled },
                    set: { enabled in
                        if enabled {
                            player.crossfadeEnabled = false
                        }
                        player.gaplessEnabled = enabled
                    }
                )
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Gapless Playback")
                        .font(.system(size: 13, weight: .semibold))

                    Text("Переключение без паузы между треками")
                        .font(.system(size: 10))
                        .foregroundStyle(AurelTheme.muted)
                }
            }
            .tint(AurelTheme.accent)

            Toggle(isOn: $player.crossfadeEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Crossfade")
                        .font(.system(size: 13, weight: .semibold))

                    Text("Плавное наложение текущего и следующего трека")
                        .font(.system(size: 10))
                        .foregroundStyle(AurelTheme.muted)
                }
            }
            .tint(AurelTheme.accent)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Длительность перехода")

                    Spacer()

                    Text(String(format: "%.1f сек", player.crossfadeDuration))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(AurelTheme.accent)
                }

                Slider(
                    value: $player.crossfadeDuration,
                    in: 1 ... 12,
                    step: 0.5
                )
                .tint(AurelTheme.accent)
                .disabled(!player.crossfadeEnabled)
                .opacity(player.crossfadeEnabled ? 1 : 0.4)

                HStack {
                    Text("1 сек")
                    Spacer()
                    Text("12 сек")
                }
                .font(.system(size: 9))
                .foregroundStyle(AurelTheme.muted)
            }

            Text("Gapless и Crossfade работают в разных режимах. При включении Crossfade Gapless отключается автоматически.")
                .font(.system(size: 10))
                .foregroundStyle(AurelTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(
            .white.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 20)
        )
    }

    // MARK: - Normalization Panel

    private var normalizationPanel: some View {
        VStack(alignment: .leading, spacing: 18) {

            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("LOUDNESS NORMALIZATION")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.5)

                    Text("Выравнивание громкости")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                }

                Spacer()

                Image(systemName: "waveform.path")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(AurelTheme.accent)
            }

            Divider()
                .overlay(.white.opacity(0.08))

            Toggle(
                isOn: $player.normalizationEnabled
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Нормализация")
                        .font(.system(size: 13, weight: .semibold))

                    Text("Автоматическая коррекция уровня громкости")
                        .font(.system(size: 10))
                        .foregroundStyle(AurelTheme.muted)
                }
            }
            .tint(AurelTheme.accent)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Целевой уровень RMS")
                        .font(.system(size: 12, weight: .medium))

                    Spacer()

                    Text(String(format: "%.0f dB", player.targetRMSDB))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(AurelTheme.accent)
                }

                Slider(
                    value: Binding(
                        get: { player.targetRMSDB },
                        set: { player.setNormalizationTarget($0) }
                    ),
                    in: -24 ... -12,
                    step: 1
                )
                .tint(AurelTheme.accent)

                HStack {
                    Text("−24 dB")
                    Spacer()
                    Text("−12 dB")
                }
                .font(.system(size: 9))
                .foregroundStyle(AurelTheme.muted)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Потолок пиков")
                        .font(.system(size: 12, weight: .medium))

                    Spacer()

                    Text(String(format: "%.0f dB", player.peakCeilingDB))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(AurelTheme.accent)
                }

                Slider(
                    value: Binding(
                        get: { player.peakCeilingDB },
                        set: { player.setPeakCeiling($0) }
                    ),
                    in: -6 ... 0,
                    step: 0.5
                )
                .tint(AurelTheme.accent)

                HStack {
                    Text("−6 dB")
                    Spacer()
                    Text("0 dB")
                }
                .font(.system(size: 9))
                .foregroundStyle(AurelTheme.muted)
            }

            Divider()
                .overlay(.white.opacity(0.08))

            // MARK: Analysis

            VStack(alignment: .leading, spacing: 10) {
                Text("АНАЛИЗ ТРЕКА")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.5)

                if let track = player.currentTrack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)

                        Text(track.artist)
                            .font(.system(size: 10))
                            .foregroundStyle(AurelTheme.muted)
                            .lineLimit(1)
                    }
                } else {
                    Text("Сначала выбери музыкальный трек.")
                        .font(.system(size: 11))
                        .foregroundStyle(AurelTheme.muted)
                }

                Button {
                    player.analyzeCurrentTrack()
                } label: {
                    HStack(spacing: 8) {
                        if player.isAnalyzingReplayGain {
                            ProgressView()
                                .tint(.black)
                        } else {
                            Image(systemName: "waveform.badge.magnifyingglass")
                        }

                        Text(
                            player.isAnalyzingReplayGain
                            ? "Анализ выполняется..."
                            : "Анализировать текущий трек"
                        )
                    }
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        AurelTheme.accent,
                        in: RoundedRectangle(cornerRadius: 12)
                    )
                }
                .buttonStyle(.plain)
                .disabled(
                    player.currentTrack == nil ||
                    player.isAnalyzingReplayGain
                )
                .opacity(
                    player.currentTrack == nil ||
                    player.isAnalyzingReplayGain ? 0.45 : 1
                )
            }

            // MARK: Analysis Results

            if let analysis = player.replayGainAnalysis {
                VStack(alignment: .leading, spacing: 12) {
                    Text("РЕЗУЛЬТАТ АНАЛИЗА")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.5)
                        .foregroundStyle(AurelTheme.accent)

                    HStack(spacing: 10) {
                        metricCard(
                            title: "RMS",
                            value: String(format: "%.1f dB", analysis.rmsDB)
                        )

                        metricCard(
                            title: "PEAK",
                            value: String(format: "%.1f dB", analysis.peakDB)
                        )
                    }

                    HStack {
                        Text("Расчётная коррекция")
                            .font(.system(size: 11))
                            .foregroundStyle(AurelTheme.muted)

                        Spacer()

                        Text(
                            String(
                                format: "%+.1f dB",
                                analysis.gainDB(
                                    targetRMSDB: player.targetRMSDB,
                                    peakCeilingDB: player.peakCeilingDB
                                )
                            )
                        )
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(AurelTheme.accent)
                    }

                    Button("Удалить результат анализа") {
                        player.clearCurrentReplayGainAnalysis()
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(AurelTheme.muted)
                }
                .padding(13)
                .background(
                    .white.opacity(0.035),
                    in: RoundedRectangle(cornerRadius: 14)
                )
            } else {
                Text("Результаты анализа появятся здесь.")
                    .font(.system(size: 10))
                    .foregroundStyle(AurelTheme.muted)
            }

            HStack(spacing: 7) {
                Image(systemName: "info.circle")
                Text(
                    "Это RMS-нормализация, а не стандартизированный ReplayGain или LUFS. " +
                    "Потолок пиков ограничивает расчёт усиления, но не заменяет настоящий лимитер."
                )
            }
            .font(.system(size: 10))
            .foregroundStyle(AurelTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(
            .white.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 20)
        )
    }

    private func metricCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .tracking(1)
                .foregroundStyle(AurelTheme.muted)

            Text(value)
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            .white.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 11)
        )
    }

    // MARK: - Equalizer

    private func eqSliders(verticalHeight: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 8) {
            ForEach(player.equalizerGains.indices, id: \.self) { index in
                VStack(spacing: 9) {
                    Text(String(format: "%.0f", player.equalizerGains[index]))
                        .font(.system(size: 8, weight: .medium, design: .monospaced))
                        .foregroundStyle(AurelTheme.muted)

                    Slider(
                        value: Binding(
                            get: {
                                Double(player.equalizerGains[index])
                            },
                            set: {
                                player.setEQGain(Float($0), at: index)
                            }
                        ),
                        in: -12 ... 12,
                        step: 0.5
                    )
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

    // MARK: - Presets

    private func applyPreset(_ name: String) {
        selectedPreset = name

        let values: [Float]

        switch name {
        case "Warm":
            values = [3, 2.5, 2, 1, 0, -0.5, -1, -1, 0, 1]

        case "Bass":
            values = [5, 4, 3, 1, 0, 0, 0, 0, 0, 0]

        case "Vocal":
            values = [-2, -1, 0, 1, 2, 3, 2, 1, 0, -1]

        default:
            values = Array(repeating: 0, count: 10)
        }

        player.equalizerGains = values
    }
}
