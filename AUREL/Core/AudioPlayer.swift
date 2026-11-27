import Foundation
import AVFoundation
import Combine

@MainActor
final class AudioPlayer: ObservableObject {
    @Published private(set) var currentTrack: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var lastError: String?

    @Published var equalizerGains: [Float] = Array(repeating: 0, count: 10) {
        didSet { applyEqualizer() }
    }

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let equalizer: AVAudioUnitEQ
    private var audioFile: AVAudioFile?
    private var queue: [Track] = []
    private var queueIndex = 0
    private var scheduleGeneration = 0

    private let frequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    init() {
        equalizer = AVAudioUnitEQ(numberOfBands: 10)
        for (index, band) in equalizer.bands.enumerated() {
            band.filterType = .parametric
            band.frequency = frequencies[index]
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }
        engine.attach(playerNode)
        engine.attach(equalizer)
        engine.connect(playerNode, to: equalizer, format: nil)
        engine.connect(equalizer, to: engine.mainMixerNode, format: nil)
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            try engine.start()
        } catch {
            lastError = "Не удалось запустить аудиодвижок: \(error.localizedDescription)"
        }
    }

    func play(_ track: Track, from tracks: [Track]) {
        queue = tracks
        queueIndex = tracks.firstIndex(of: track) ?? 0
        loadCurrent()
    }

    func togglePlayback() {
        if playerNode.isPlaying {
            playerNode.pause()
            isPlaying = false
        } else {
            do {
                if !engine.isRunning { try engine.start() }
                playerNode.play()
                isPlaying = true
            } catch {
                lastError = "Ошибка запуска: \(error.localizedDescription)"
            }
        }
    }

    func seek(to seconds: TimeInterval) {
        guard let file = audioFile else { return }
        let safeSeconds = max(0, min(seconds, duration))
        let sampleRate = file.processingFormat.sampleRate
        let targetFrame = AVAudioFramePosition(safeSeconds * sampleRate)
        scheduleGeneration += 1
        playerNode.stop()
        schedule(from: targetFrame, generation: scheduleGeneration)
        currentTime = safeSeconds
        playerNode.play()
        isPlaying = true
    }

    func next() {
        guard !queue.isEmpty else { return }
        queueIndex = (queueIndex + 1) % queue.count
        loadCurrent()
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
        } else {
            queueIndex = (queueIndex - 1 + queue.count) % queue.count
            loadCurrent()
        }
    }

    func setEQGain(_ gain: Float, at index: Int) {
        guard equalizerGains.indices.contains(index) else { return }
        equalizerGains[index] = max(-12, min(12, gain))
    }

    private func applyEqualizer() {
        for index in equalizer.bands.indices where equalizerGains.indices.contains(index) {
            equalizer.bands[index].gain = equalizerGains[index]
        }
    }

    private func loadCurrent() {
        guard queue.indices.contains(queueIndex) else { return }
        let track = queue[queueIndex]
        do {
            let file = try AVAudioFile(forReading: track.url)
            audioFile = file
            duration = Double(file.length) / file.processingFormat.sampleRate
            currentTime = 0
            scheduleGeneration += 1
            playerNode.stop()
            schedule(from: 0, generation: scheduleGeneration)
            if !engine.isRunning { try engine.start() }
            playerNode.play()
            currentTrack = track
            isPlaying = true
            lastError = nil
        } catch {
            isPlaying = false
            lastError = "Не удалось декодировать файл. Этот формат может не поддерживаться AVAudioFile: \(error.localizedDescription)"
        }
    }

    private func schedule(from frame: AVAudioFramePosition, generation: Int) {
        guard let file = audioFile else { return }
        let remaining = AVAudioFrameCount(max(0, file.length - frame))
        guard remaining > 0 else {
            isPlaying = false
            return
        }
        do {
            try file.framePosition = frame
        } catch {
            lastError = "Не удалось изменить позицию файла: \(error.localizedDescription)"
            return
        }
        playerNode.scheduleSegment(file, startingFrame: frame, frameCount: remaining, at: nil) { [weak self] in
            Task { @MainActor in
                guard let self, self.scheduleGeneration == generation else { return }
                self.isPlaying = false
                self.currentTime = self.duration
            }
        }
    }
}
