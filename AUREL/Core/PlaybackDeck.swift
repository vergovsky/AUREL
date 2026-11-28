
import Foundation
import AVFoundation

@MainActor
final class PlaybackDeck {

    let player = AVAudioPlayerNode()
    let mixer = AVAudioMixerNode()

    private(set) var audioFile: AVAudioFile?
    private(set) var scheduledStartFrame: AVAudioFramePosition = 0

    private var scheduleGeneration = 0

    init(
        engine: AVAudioEngine,
        transitionMixer: AVAudioMixerNode
    ) {
        engine.attach(player)
        engine.attach(mixer)

        engine.connect(player, to: mixer, format: nil)
        engine.connect(mixer, to: transitionMixer, format: nil)

        mixer.outputVolume = 1
    }

    var isPlaying: Bool {
        player.isPlaying
    }

    var duration: TimeInterval {
        guard let file = audioFile,
              file.processingFormat.sampleRate > 0 else {
            return 0
        }

        return Double(file.length) / file.processingFormat.sampleRate
    }

    func load(url: URL) throws {
        stop()

        let file = try AVAudioFile(forReading: url)

        guard file.length > 0,
              file.processingFormat.sampleRate > 0 else {
            throw NSError(
                domain: "AUREL.PlaybackDeck",
                code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "Аудиофайл пуст или имеет некорректный формат."
                ]
            )
        }

        audioFile = file
    }

    func schedule(
        from frame: AVAudioFramePosition = 0,
        at time: AVAudioTime? = nil,
        completion: @escaping () -> Void
    ) {
        guard let file = audioFile else { return }

        let safeFrame = max(0, min(frame, file.length))
        let remainingFrames = file.length - safeFrame

        guard remainingFrames > 0 else {
            completion()
            return
        }

        scheduleGeneration += 1
        let generation = scheduleGeneration

        scheduledStartFrame = safeFrame

        let frameCount = AVAudioFrameCount(
            min(Int64(UInt32.max), remainingFrames)
        )

        player.scheduleSegment(
            file,
            startingFrame: safeFrame,
            frameCount: frameCount,
            at: time,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.scheduleGeneration == generation else {
                    return
                }

                completion()
            }
        }
    }

    func play() {
        guard audioFile != nil else { return }

        if !player.isPlaying {
            player.play()
        }
    }

    func pause() {
        if player.isPlaying {
            player.pause()
        }
    }

    func stop() {
        scheduleGeneration += 1
        player.stop()
        audioFile = nil
        scheduledStartFrame = 0
    }

    func setVolume(_ volume: Float) {
        mixer.outputVolume = min(1, max(0, volume))
    }

    func currentTime() -> TimeInterval? {
        guard
            let file = audioFile,
            let renderTime = player.lastRenderTime,
            let playerTime = player.playerTime(forNodeTime: renderTime),
            playerTime.isSampleTimeValid,
            file.processingFormat.sampleRate > 0,
            playerTime.sampleRate > 0
        else {
            return nil
        }

        let start = Double(scheduledStartFrame)
            / file.processingFormat.sampleRate

        let elapsed = Double(max(0, playerTime.sampleTime))
            / playerTime.sampleRate

        return min(duration, max(0, start + elapsed))
    }
}
