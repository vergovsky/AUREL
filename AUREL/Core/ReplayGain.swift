
import Foundation
import AVFoundation
import Combine

struct ReplayGainAnalysis: Codable, Hashable {
    let fileKey: String
    let rmsDB: Double
    let peakDB: Double
    let analyzedAt: Date

    func gainDB(
        targetRMSDB: Double = -18,
        peakCeilingDB: Double = -1,
        maximumGainDB: Double = 12
    ) -> Double {
        let requestedGain = targetRMSDB - rmsDB
        let peakLimitedGain = peakCeilingDB - peakDB

        return min(
            maximumGainDB,
            max(-24, min(requestedGain, peakLimitedGain))
        )
    }
}

enum ReplayGainAnalyzer {

    static func analyze(url: URL) async throws -> ReplayGainAnalysis {
        try await Task.detached(priority: .utility) {
            try analyzeSynchronously(url: url)
        }.value
    }

    private static func analyzeSynchronously(
        url: URL
    ) throws -> ReplayGainAnalysis {

        let file = try AVAudioFile(
            forReading: url,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )

        let format = file.processingFormat
        let channelCount = Int(format.channelCount)

        guard channelCount > 0 else {
            throw analysisError("В аудиофайле нет каналов.")
        }

        let bufferSize: AVAudioFrameCount = 8192

        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: format,
            frameCapacity: bufferSize
        ) else {
            throw analysisError("Не удалось создать аудиобуфер.")
        }

        guard let channels = buffer.floatChannelData else {
            throw analysisError("Не удалось прочитать аудиоданные.")
        }

        var sumSquares = 0.0
        var sampleCount: Int64 = 0
        var peak = 0.0

        while true {
            try file.read(into: buffer, frameCount: bufferSize)

            let frames = Int(buffer.frameLength)
            if frames == 0 { break }

            for channel in 0..<channelCount {
                let samples = channels[channel]

                for frame in 0..<frames {
                    let sample = Double(samples[frame])
                    sumSquares += sample * sample
                    peak = max(peak, abs(sample))
                    sampleCount += 1
                }
            }
        }

        guard sampleCount > 0 else {
            throw analysisError("Аудиофайл пуст.")
        }

        let rms = sqrt(sumSquares / Double(sampleCount))

        let rmsDB = rms > 0 ? 20 * log10(rms) : -120
        let peakDB = peak > 0 ? 20 * log10(peak) : -120

        return ReplayGainAnalysis(
            fileKey: fileKey(for: url),
            rmsDB: rmsDB,
            peakDB: peakDB,
            analyzedAt: Date()
        )
    }

    static func fileKey(for url: URL) -> String {
        url.standardizedFileURL.absoluteString
    }

    private static func analysisError(_ message: String) -> NSError {
        NSError(
            domain: "AUREL.ReplayGain",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}

@MainActor
final class ReplayGainStore: ObservableObject {

    @Published private(set) var analyses: [String: ReplayGainAnalysis] = [:]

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

        storageURL = directory.appendingPathComponent(
            "replaygain-analysis.json"
        )

        try? fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        restore()
    }

    func analysis(for url: URL) -> ReplayGainAnalysis? {
        analyses[ReplayGainAnalyzer.fileKey(for: url)]
    }

    func save(_ analysis: ReplayGainAnalysis) {
        analyses[analysis.fileKey] = analysis
        persist()
    }

    func removeAnalysis(for url: URL) {
        analyses.removeValue(
            forKey: ReplayGainAnalyzer.fileKey(for: url)
        )
        persist()
    }

    func clear() {
        analyses.removeAll()
        persist()
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(analyses)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            print(
                "AUREL: Не удалось сохранить анализ громкости: "
                + error.localizedDescription
            )
        }
    }

    private func restore() {
        guard
            let data = try? Data(contentsOf: storageURL),
            let restored = try? JSONDecoder().decode(
                [String: ReplayGainAnalysis].self,
                from: data
            )
        else {
            return
        }

        analyses = restored
    }
}
