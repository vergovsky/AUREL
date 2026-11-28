import Foundation
import AVFoundation

@MainActor
final class PlaybackTransitionController {

    private(set) var isTransitioning = false

    private var transitionTimer: Timer?
    private var transitionStart: Date?
    private var transitionDuration: TimeInterval = 4

    private weak var outgoingMixer: AVAudioMixerNode?
    private weak var incomingMixer: AVAudioMixerNode?

    private var completion: (() -> Void)?

    func beginCrossfade(
        from outgoing: AVAudioMixerNode,
        to incoming: AVAudioMixerNode,
        duration: TimeInterval,
        completion: @escaping () -> Void
    ) {
        cancel()

        outgoingMixer = outgoing
        incomingMixer = incoming

        transitionDuration = min(12, max(1, duration))
        transitionStart = Date()

        self.completion = completion

        outgoing.outputVolume = 1
        incoming.outputVolume = 0

        isTransitioning = true

        transitionTimer = Timer.scheduledTimer(
            withTimeInterval: 0.02,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateCrossfade()
            }
        }
    }

    private func updateCrossfade() {
        guard
            isTransitioning,
            let start = transitionStart,
            let outgoing = outgoingMixer,
            let incoming = incomingMixer
        else {
            cancel()
            return
        }

        let elapsed = Date().timeIntervalSince(start)
        let progress = min(1, max(0, elapsed / transitionDuration))
        let angle = progress * (.pi / 2)

        outgoing.outputVolume = Float(cos(angle))
        incoming.outputVolume = Float(sin(angle))

        if progress >= 1 {
            finish()
        }
    }

    private func finish() {
        transitionTimer?.invalidate()
        transitionTimer = nil

        outgoingMixer?.outputVolume = 0
        incomingMixer?.outputVolume = 1

        isTransitioning = false
        transitionStart = nil

        outgoingMixer = nil
        incomingMixer = nil

        let callback = completion
        completion = nil

        callback?()
    }

    func cancel() {
        transitionTimer?.invalidate()
        transitionTimer = nil

        outgoingMixer?.outputVolume = 1
        incomingMixer?.outputVolume = 0

        outgoingMixer = nil
        incomingMixer = nil

        transitionStart = nil
        completion = nil

        isTransitioning = false
    }

    deinit {
        transitionTimer?.invalidate()
    }
}