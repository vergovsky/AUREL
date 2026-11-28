import Foundation
import AVFoundation
import Combine
import MediaPlayer

@MainActor
final class AudioPlayer: ObservableObject {

    // MARK: - Published state

    @Published private(set) var currentTrack: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var lastError: String?

    @Published private(set) var queueTracks: [Track] = []
    @Published private(set) var currentQueueIndex: Int?

    @Published private(set) var playbackHistory: [PlaybackHistoryEntry] = []
    @Published private(set) var smartShuffleEnabled = false

    @Published private(set) var replayGainAnalysis: ReplayGainAnalysis?
    @Published private(set) var isAnalyzingReplayGain = false

    @Published var normalizationEnabled = false {
        didSet { applyReplayGain() }
    }

    @Published var targetRMSDB: Double = -18 {
        didSet { applyReplayGain() }
    }

    @Published var peakCeilingDB: Double = -1 {
        didSet { applyReplayGain() }
    }

    @Published var equalizerGains: [Float] = Array(repeating: 0, count: 10) {
        didSet { applyEqualizer() }
    }

    // MARK: - Transition settings

    @Published var gaplessEnabled = true {
        didSet { resetStandbyDeck() }
    }

    @Published var crossfadeEnabled = false {
        didSet {
            if crossfadeEnabled {
                gaplessEnabled = false
            }
            resetStandbyDeck()
        }
    }

    @Published var crossfadeDuration: Double = 4 {
        didSet {
            crossfadeDuration = min(12, max(1, crossfadeDuration))
            resetStandbyDeck()
        }
    }

    // MARK: - Audio engine

    private let engine = AVAudioEngine()
    private let transitionMixer = AVAudioMixerNode()
    private let gainStage: AVAudioUnitEQ
    private let equalizer: AVAudioUnitEQ

    private var deckA: PlaybackDeck!
    private var deckB: PlaybackDeck!
    private var activeIsA = true

    private var activeDeck: PlaybackDeck {
        activeIsA ? deckA : deckB
    }

    private var standbyDeck: PlaybackDeck {
        activeIsA ? deckB : deckA
    }

    private let transitionController = PlaybackTransitionController()

    private var standbyPrepared = false
    private var standbyScheduledForGapless = false
    private var crossfadeStarted = false
    private var standbyTrackID: UUID?

    private let historyStore = PlaybackHistoryStore()
    private let replayGainStore = ReplayGainStore()

    private var analysisGeneration = 0
    private var progressTimer: Timer?

    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var shouldResumeAfterInterruption = false
    private var lastNowPlayingUpdate: TimeInterval = 0

    private var remoteCommandTargets: [(command: MPRemoteCommand, target: Any)] = []

    private let frequencies: [Float] = [
        32, 64, 125, 250, 500,
        1000, 2000, 4000, 8000, 16000
    ]

    // MARK: - Initialization

    init() {
        gainStage = AVAudioUnitEQ(numberOfBands: 0)
        equalizer = AVAudioUnitEQ(numberOfBands: 10)

        playbackHistory = historyStore.entries

        for (index, band) in equalizer.bands.enumerated() {
            band.filterType = .parametric
            band.frequency = frequencies[index]
            band.bandwidth = 1
            band.gain = 0
            band.bypass = false
        }

        gainStage.globalGain = 0

        engine.attach(transitionMixer)
        engine.attach(gainStage)
        engine.attach(equalizer)

        engine.connect(
            transitionMixer,
            to: gainStage,
            format: nil
        )

        engine.connect(
            gainStage,
            to: equalizer,
            format: nil
        )

        engine.connect(
            equalizer,
            to: engine.mainMixerNode,
            format: nil
        )

        deckA = PlaybackDeck(
            engine: engine,
            transitionMixer: transitionMixer
        )

        deckB = PlaybackDeck(
            engine: engine,
            transitionMixer: transitionMixer
        )

        deckA.setVolume(1)
        deckB.setVolume(0)

        do {
            try configureAudioSession()
            try engine.start()
        } catch {
            lastError = "╨Э╨╡ ╤Г╨┤╨░╨╗╨╛╤Б╤М ╨╖╨░╨┐╤Г╤Б╤В╨╕╤В╤М ╨░╤Г╨┤╨╕╨╛╨┤╨▓╨╕╨╢╨╛╨║: \(error.localizedDescription)"
        }

        observeAudioSessionEvents()
        configureRemoteCommands()

        progressTimer = Timer.scheduledTimer(
            withTimeInterval: 0.1,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateProgress()
            }
        }
    }

    deinit {
        progressTimer?.invalidate()

        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }

        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
        }

        for item in remoteCommandTargets {
            item.command.removeTarget(item.target)
        }
    }

    // MARK: - Audio session

    private func configureAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
    }

    private func ensureEngineRunning() throws {
        try configureAudioSession()

        if !engine.isRunning {
            try engine.start()
        }
    }

    // MARK: - Audio session events

    private func observeAudioSessionEvents() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in
                self?.handleAudioInterruption(notification)
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in
                self?.handleRouteChange(notification)
            }
        }
    }

    private func handleAudioInterruption(_ notification: Notification) {
        guard
            let userInfo = notification.userInfo,
            let number = userInfo[AVAudioSessionInterruptionTypeKey] as? NSNumber
        else { return }

        let type = AVAudioSession.InterruptionType(rawValue: number.uintValue)

        switch type {
        case .began:
            updateProgress()
            shouldResumeAfterInterruption = isPlaying
            pauseDecksForSystemEvent()
            isPlaying = false
            updateNowPlayingInfo(force: true)

        case .ended:
            let optionNumber =
                userInfo[AVAudioSessionInterruptionOptionKey] as? NSNumber

            let options = AVAudioSession.InterruptionOptions(
                rawValue: optionNumber?.uintValue ?? 0
            )

            let shouldResume = options.contains(.shouldResume)
                && shouldResumeAfterInterruption

            shouldResumeAfterInterruption = false

            if shouldResume {
                resumeAfterSystemEvent()
            }

        case .none:
            shouldResumeAfterInterruption = false

        @unknown default:
            shouldResumeAfterInterruption = false
        }
    }

    private func handleRouteChange(_ notification: Notification) {
        guard
            let userInfo = notification.userInfo,
            let number = userInfo[AVAudioSessionRouteChangeReasonKey] as? NSNumber
        else { return }

        let reason = AVAudioSession.RouteChangeReason(rawValue: number.uintValue)

        if reason == .oldDeviceUnavailable {
            updateProgress()
            shouldResumeAfterInterruption = false
            pauseDecksForSystemEvent()
            isPlaying = false
            updateNowPlayingInfo(force: true)
        }
    }

    private func pauseDecksForSystemEvent() {
        transitionController.cancel()
        activeDeck.pause()
        standbyDeck.stop()
        standbyPrepared = false
        standbyScheduledForGapless = false
        crossfadeStarted = false
        standbyTrackID = nil
        activeDeck.setVolume(1)
        standbyDeck.setVolume(0)
    }

    private func resumeAfterSystemEvent() {
        guard activeDeck.audioFile != nil else { return }

        do {
            try ensureEngineRunning()

            if duration > 0 && currentTime >= duration {
                activeDeck.stop()
                try activeDeck.load(url: currentTrack!.url)
                scheduleActiveDeck(from: 0)
                currentTime = 0
            }

            activeDeck.play()
            isPlaying = true
            lastError = nil
            updateNowPlayingInfo(force: true)
        } catch {
            isPlaying = false
            lastError = "╨Э╨╡ ╤Г╨┤╨░╨╗╨╛╤Б╤М ╨▓╨╛╨╖╨╛╨▒╨╜╨╛╨▓╨╕╤В╤М ╨▓╨╛╤Б╨┐╤А╨╛╨╕╨╖╨▓╨╡╨┤╨╡╨╜╨╕╨╡: \(error.localizedDescription)"
            updateNowPlayingInfo(force: true)
        }
    }

    // MARK: - Media controls

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        let playTarget = center.playCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            self.playback()
            return .success
        }
        remoteCommandTargets.append((center.playCommand, playTarget))

        let pauseTarget = center.pauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            self.pausePlayback()
            return .success
        }
        remoteCommandTargets.append((center.pauseCommand, pauseTarget))

        let toggleTarget = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            self.togglePlayback()
            return .success
        }
        remoteCommandTargets.append((center.togglePlayPauseCommand, toggleTarget))

        let nextTarget = center.nextTrackCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            self.next()
            return .success
        }
        remoteCommandTargets.append((center.nextTrackCommand, nextTarget))

        let previousTarget = center.previousTrackCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            self.previous()
            return .success
        }
        remoteCommandTargets.append((center.previousTrackCommand, previousTarget))

        let positionTarget = center.changePlaybackPositionCommand.addTarget {
            [weak self] event in
            guard
                let self,
                let position = event as? MPChangePlaybackPositionCommandEvent
            else { return .commandFailed }

            self.seek(to: position.positionTime)
            return .success
        }

        remoteCommandTargets.append(
            (center.changePlaybackPositionCommand, positionTarget)
        )

        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
        center.changePlaybackPositionCommand.isEnabled = true
    }

    private func updateNowPlayingInfo(force: Bool = false) {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        let now = Date.timeIntervalSinceReferenceDate

        if !force && now - lastNowPlayingUpdate < 0.5 {
            return
        }

        lastNowPlayingUpdate = now

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0
        ]

        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info

        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = canGoNext
        center.previousTrackCommand.isEnabled = canGoPrevious
    }

    // MARK: - Playback history

    private func recordPlayback(_ track: Track) {
        historyStore.record(track)
        playbackHistory = historyStore.entries
    }

    func clearPlaybackHistory() {
        historyStore.clear()
        playbackHistory = []
    }

    // MARK: - Smart Shuffle

    func toggleSmartShuffle() {
        smartShuffleEnabled.toggle()

        if smartShuffleEnabled {
            shuffleUpcomingTracks()
        }

        resetStandbyDeck()
        updateNowPlayingInfo(force: true)
    }

    private func shuffleUpcomingTracks() {
        let startIndex = currentQueueIndex.map { $0 + 1 } ?? 0
        guard startIndex < queueTracks.count else { return }

        let upcoming = Array(queueTracks[startIndex...])
        let recentIDs = Set(playbackHistory.prefix(8).map { $0.trackID })

        let lessRecentlyPlayed = upcoming
            .filter { !recentIDs.contains($0.id) }
            .shuffled()

        let recentlyPlayed = upcoming
            .filter { recentIDs.contains($0.id) }
            .shuffled()

        queueTracks.replaceSubrange(
            startIndex..<queueTracks.count,
            with: lessRecentlyPlayed + recentlyPlayed
        )
    }

    // MARK: - Queue

    var canGoNext: Bool {
        guard let index = currentQueueIndex else { return false }
        return index + 1 < queueTracks.count
    }

    var canGoPrevious: Bool {
        guard let index = currentQueueIndex else { return false }
        return index > 0 || currentTime > 3
    }

    func addToQueue(_ track: Track) {
        guard !queueTracks.contains(where: { $0.id == track.id }) else {
            return
        }

        queueTracks.append(track)
        updateNowPlayingInfo(force: true)
    }

    func playNext(_ track: Track) {
        guard currentTrack?.id != track.id else { return }

        let currentID = currentTrack?.id
        queueTracks.removeAll { $0.id == track.id }

        let insertionIndex: Int

        if let currentID,
           let index = queueTracks.firstIndex(where: { $0.id == currentID }) {
            currentQueueIndex = index
            insertionIndex = index + 1
        } else {
            currentQueueIndex = nil
            insertionIndex = 0
        }

        queueTracks.insert(track, at: insertionIndex)
        resetStandbyDeck()
        updateNowPlayingInfo(force: true)
    }

    func removeFromQueue(at index: Int) {
        guard queueTracks.indices.contains(index) else { return }

        let wasCurrent = index == currentQueueIndex
        queueTracks.remove(at: index)

        guard let currentQueueIndex else {
            if wasCurrent {
                stopPlayback()
            }
            updateNowPlayingInfo(force: true)
            return
        }

        if index < currentQueueIndex {
            self.currentQueueIndex = currentQueueIndex - 1
        } else if wasCurrent {
            if queueTracks.isEmpty {
                stopPlayback()
            } else {
                let nextIndex = min(index, queueTracks.count - 1)
                self.currentQueueIndex = nextIndex
                loadCurrent(autoplay: true)
            }
        } else {
            resetStandbyDeck()
        }

        updateNowPlayingInfo(force: true)
    }

    func moveQueueItem(from source: IndexSet, to destination: Int) {
        guard !source.isEmpty else { return }

        let oldCurrentID = currentTrack?.id
        let movingTracks = source.sorted().map { queueTracks[$0] }

        for index in source.sorted(by: >) {
            queueTracks.remove(at: index)
        }

        let removedBeforeDestination = source.filter { $0 < destination }.count

        let insertionIndex = max(
            0,
            min(destination - removedBeforeDestination, queueTracks.count)
        )

        queueTracks.insert(contentsOf: movingTracks, at: insertionIndex)

        if let oldCurrentID,
           let newIndex = queueTracks.firstIndex(where: { $0.id == oldCurrentID }) {
            currentQueueIndex = newIndex
        }

        resetStandbyDeck()
        updateNowPlayingInfo(force: true)
    }

    func playQueueItem(at index: Int) {
        guard queueTracks.indices.contains(index) else { return }

        currentQueueIndex = index
        loadCurrent(autoplay: true)
    }

    func clearQueue() {
        stopPlayback()
        queueTracks.removeAll()
        currentQueueIndex = nil
        updateNowPlayingInfo(force: true)
    }

    private func stopPlayback() {
        transitionController.cancel()

        deckA.stop()
        deckB.stop()

        deckA.setVolume(0)
        deckB.setVolume(0)

        activeIsA = true
        deckA.setVolume(1)

        standbyPrepared = false
        standbyScheduledForGapless = false
        crossfadeStarted = false
        standbyTrackID = nil

        currentTrack = nil
        replayGainAnalysis = nil
        currentTime = 0
        duration = 0
        isPlaying = false
        currentQueueIndex = nil

        applyReplayGain()
        updateNowPlayingInfo(force: true)
    }

    // MARK: - Playback

    func play(_ track: Track, from tracks: [Track]) {
        queueTracks = tracks
        currentQueueIndex = tracks.firstIndex(where: { $0.id == track.id }) ?? 0

        if smartShuffleEnabled {
            shuffleUpcomingTracks()
        }

        loadCurrent(autoplay: true)
    }

    func playback() {
        guard activeDeck.audioFile != nil else { return }
        guard !activeDeck.isPlaying else { return }

        do {
            try ensureEngineRunning()

            if duration > 0 && currentTime >= duration {
                activeDeck.stop()
                try activeDeck.load(url: currentTrack!.url)
                scheduleActiveDeck(from: 0)
                currentTime = 0
            }

            activeDeck.play()
            isPlaying = true
            lastError = nil
            updateNowPlayingInfo(force: true)
        } catch {
            isPlaying = false
            lastError = "╨Ю╤И╨╕╨▒╨║╨░ ╨╖╨░╨┐╤Г╤Б╨║╨░ ╨▓╨╛╤Б╨┐╤А╨╛╨╕╨╖╨▓╨╡╨┤╨╡╨╜╨╕╤П: \(error.localizedDescription)"
            updateNowPlayingInfo(force: true)
        }
    }

    func pausePlayback() {
        guard isPlaying else {
            updateNowPlayingInfo(force: true)
            return
        }

        updateProgress()
        pauseDecksForSystemEvent()
        isPlaying = false
        updateNowPlayingInfo(force: true)
    }

    func togglePlayback() {
        if isPlaying {
            pausePlayback()
        } else {
            playback()
        }
    }

    func seek(to seconds: TimeInterval) {
        guard let file = activeDeck.audioFile else { return }

        let wasPlaying = isPlaying
        let safeSeconds = max(0, min(seconds, duration))
        let sampleRate = file.processingFormat.sampleRate

        guard sampleRate > 0 else { return }

        let targetFrame = AVAudioFramePosition(safeSeconds * sampleRate)

        transitionController.cancel()
        standbyDeck.stop()
        standbyPrepared = false
        standbyScheduledForGapless = false
        crossfadeStarted = false
        standbyTrackID = nil

        activeDeck.stop()

        do {
            try activeDeck.load(url: currentTrack!.url)
        } catch {
            isPlaying = false
            lastError = "Ошибка загрузки трека при перемотке: \(error.localizedDescription)"
            updateNowPlayingInfo(force: true)
            return
        }

        currentTime = safeSeconds

        guard targetFrame < file.length else {
            currentTime = duration
            isPlaying = false
            updateNowPlayingInfo(force: true)
            return
        }

        scheduleActiveDeck(from: targetFrame)

        if wasPlaying {
            do {
                try ensureEngineRunning()
                activeDeck.play()
                isPlaying = true
            } catch {
                isPlaying = false
                lastError = "╨Ю╤И╨╕╨▒╨║╨░ ╨┐╨╡╤А╨╡╨╝╨╛╤В╨║╨╕: \(error.localizedDescription)"
            }
        } else {
            isPlaying = false
        }

        updateNowPlayingInfo(force: true)
    }

    func next() {
        guard canGoNext, let index = currentQueueIndex else { return }

        currentQueueIndex = index + 1
        loadCurrent(autoplay: true)
    }

    func previous() {
        guard let index = currentQueueIndex else { return }

        if currentTime > 3 {
            seek(to: 0)
        } else if index > 0 {
            currentQueueIndex = index - 1
            loadCurrent(autoplay: true)
        }
    }

    // MARK: - Equalizer

    func setEQGain(_ gain: Float, at index: Int) {
        guard equalizerGains.indices.contains(index) else { return }
        equalizerGains[index] = max(-12, min(12, gain))
    }

    private func applyEqualizer() {
        for index in equalizer.bands.indices
        where equalizerGains.indices.contains(index) {
            equalizer.bands[index].gain = equalizerGains[index]
        }
    }

    // MARK: - ReplayGain / RMS normalization

    func setNormalizationEnabled(_ enabled: Bool) {
        normalizationEnabled = enabled
    }

    func setNormalizationTarget(_ targetDB: Double) {
        targetRMSDB = max(-30, min(-10, targetDB))
    }

    func setPeakCeiling(_ ceilingDB: Double) {
        peakCeilingDB = max(-6, min(0, ceilingDB))
    }

    private func applyReplayGain() {
        guard normalizationEnabled,
              let analysis = replayGainAnalysis else {
            gainStage.globalGain = 0
            return
        }

        let gainDB = analysis.gainDB(
            targetRMSDB: targetRMSDB,
            peakCeilingDB: peakCeilingDB,
            maximumGainDB: 12
        )

        gainStage.globalGain = Float(gainDB)
    }

    func analyzeCurrentTrack() {
        guard let track = currentTrack else {
            lastError = "╨б╨╜╨░╤З╨░╨╗╨░ ╨▓╤Л╨▒╨╡╤А╨╕╤В╨╡ ╤В╤А╨╡╨║ ╨┤╨╗╤П ╨░╨╜╨░╨╗╨╕╨╖╨░."
            return
        }

        guard !isAnalyzingReplayGain else { return }

        analysisGeneration += 1
        let generation = analysisGeneration
        let url = track.url
        let key = ReplayGainAnalyzer.fileKey(for: url)

        isAnalyzingReplayGain = true
        lastError = nil

        Task { [weak self] in
            do {
                let analysis = try await ReplayGainAnalyzer.analyze(url: url)

                guard let self else { return }

                self.replayGainStore.save(analysis)

                if generation == self.analysisGeneration {
                    self.isAnalyzingReplayGain = false
                }

                if self.currentTrack.map({
                    ReplayGainAnalyzer.fileKey(for: $0.url) == key
                }) == true {
                    self.replayGainAnalysis = analysis
                    self.applyReplayGain()
                }
            } catch {
                guard let self else { return }

                if generation == self.analysisGeneration {
                    self.isAnalyzingReplayGain = false
                    self.lastError = "╨Э╨╡ ╤Г╨┤╨░╨╗╨╛╤Б╤М ╨┐╤А╨╛╨░╨╜╨░╨╗╨╕╨╖╨╕╤А╨╛╨▓╨░╤В╤М ╤В╤А╨╡╨║: \(error.localizedDescription)"
                }
            }
        }
    }

    func clearCurrentReplayGainAnalysis() {
        guard let track = currentTrack else { return }

        replayGainStore.removeAnalysis(for: track.url)
        replayGainAnalysis = nil
        applyReplayGain()
    }

    // MARK: - Track loading

    private func loadCurrent(autoplay: Bool) {
        guard let index = currentQueueIndex,
              queueTracks.indices.contains(index) else {
            stopPlayback()
            return
        }

        transitionController.cancel()
        deckA.stop()
        deckB.stop()

        activeIsA = true
        deckA.setVolume(1)
        deckB.setVolume(0)

        standbyPrepared = false
        standbyScheduledForGapless = false
        crossfadeStarted = false
        standbyTrackID = nil

        isPlaying = false

        let track = queueTracks[index]

        do {
            try activeDeck.load(url: track.url)

            guard let file = activeDeck.audioFile else {
                throw NSError(
                    domain: "AUREL.AudioPlayer",
                    code: 2,
                    userInfo: [
                        NSLocalizedDescriptionKey: "╨Э╨╡ ╤Г╨┤╨░╨╗╨╛╤Б╤М ╨┐╤А╨╛╤З╨╕╤В╨░╤В╤М ╨░╤Г╨┤╨╕╨╛╤Д╨░╨╣╨╗."
                    ]
                )
            }

            let sampleRate = file.processingFormat.sampleRate

            guard sampleRate > 0 else {
                throw NSError(
                    domain: "AUREL.AudioPlayer",
                    code: 1,
                    userInfo: [
                        NSLocalizedDescriptionKey: "╨Э╨╡╨║╨╛╤А╤А╨╡╨║╤В╨╜╨░╤П ╤З╨░╤Б╤В╨╛╤В╨░ ╨┤╨╕╤Б╨║╤А╨╡╤В╨╕╨╖╨░╤Ж╨╕╨╕."
                    ]
                )
            }

            currentTrack = track
            duration = Double(file.length) / sampleRate
            currentTime = 0

            replayGainAnalysis = replayGainStore.analysis(for: track.url)
            applyReplayGain()

            scheduleActiveDeck(from: 0)

            if autoplay {
                try ensureEngineRunning()
                activeDeck.play()
                isPlaying = true
                recordPlayback(track)
            }

            lastError = nil
            updateNowPlayingInfo(force: true)
        } catch {
            activeDeck.stop()
            currentTrack = nil
            isPlaying = false
            currentTime = 0
            duration = 0
            replayGainAnalysis = nil
            applyReplayGain()

            lastError = """
            ╨Э╨╡ ╤Г╨┤╨░╨╗╨╛╤Б╤М ╨╛╤В╨║╤А╤Л╤В╤М ╨░╤Г╨┤╨╕╨╛╤Д╨░╨╣╨╗.
            ╨Т╨╛╨╖╨╝╨╛╨╢╨╜╨╛, ╤Д╨╛╤А╨╝╨░╤В ╨╜╨╡ ╨┐╨╛╨┤╨┤╨╡╤А╨╢╨╕╨▓╨░╨╡╤В╤Б╤П: \(error.localizedDescription)
            """

            updateNowPlayingInfo(force: true)
        }
    }

    private func scheduleActiveDeck(from frame: AVAudioFramePosition) {
        activeDeck.schedule(from: frame) { [weak self, weak deck = activeDeck] in
            guard let self,
                  let deck,
                  deck === self.activeDeck else {
                return
            }

            self.handleTrackFinished()
        }
    }

    // MARK: - Standby deck preparation

    private func resetStandbyDeck() {
        guard deckA != nil, deckB != nil else { return }

        transitionController.cancel()
        standbyDeck.stop()
        standbyDeck.setVolume(0)

        standbyPrepared = false
        standbyScheduledForGapless = false
        crossfadeStarted = false
        standbyTrackID = nil

        activeDeck.setVolume(1)
    }

    private func prepareStandbyDeck() {
        guard canGoNext,
              let index = currentQueueIndex,
              queueTracks.indices.contains(index + 1) else {
            return
        }

        let nextTrack = queueTracks[index + 1]

        if standbyPrepared && standbyTrackID == nextTrack.id {
            return
        }

        standbyDeck.stop()
        standbyDeck.setVolume(0)

        do {
            try standbyDeck.load(url: nextTrack.url)
            standbyPrepared = true
            standbyScheduledForGapless = false
            crossfadeStarted = false
            standbyTrackID = nextTrack.id
        } catch {
            standbyPrepared = false
            standbyTrackID = nil
            lastError = "╨Э╨╡ ╤Г╨┤╨░╨╗╨╛╤Б╤М ╨┐╨╛╨┤╨│╨╛╤В╨╛╨▓╨╕╤В╤М ╤Б╨╗╨╡╨┤╤Г╤О╤Й╨╕╨╣ ╤В╤А╨╡╨║: \(error.localizedDescription)"
        }
    }

    // MARK: - Gapless scheduling

    private func scheduleGaplessTransition(remaining: TimeInterval) {
        guard gaplessEnabled,
              !crossfadeEnabled,
              standbyPrepared,
              !standbyScheduledForGapless,
              remaining > 0 else {
            return
        }

        guard
            let renderTime = activeDeck.player.lastRenderTime,
            renderTime.isHostTimeValid
        else {
            return
        }

        let hostDelay = AVAudioTime.hostTime(forSeconds: remaining)
        let targetHostTime = renderTime.hostTime + hostDelay
        let startTime = AVAudioTime(hostTime: targetHostTime)

        standbyDeck.schedule(from: 0, at: startTime) { [weak self, weak deck = standbyDeck] in
            guard let self,
                  let deck,
                  deck === self.activeDeck else {
                return
            }

            self.handleTrackFinished()
        }

        standbyDeck.play()
        standbyScheduledForGapless = true
    }

    // MARK: - Crossfade

    private func beginCrossfadeIfNeeded(remaining: TimeInterval) {
        guard crossfadeEnabled,
              standbyPrepared,
              !crossfadeStarted,
              remaining <= crossfadeDuration,
              remaining > 0,
              standbyDeck.duration > crossfadeDuration + 0.5 else {
            return
        }

        do {
            try ensureEngineRunning()

            standbyDeck.schedule(from: 0) { [weak self, weak deck = standbyDeck] in
                guard let self,
                      let deck,
                      deck === self.activeDeck else {
                    return
                }

                self.handleTrackFinished()
            }

            standbyDeck.setVolume(0)
            standbyDeck.play()

            crossfadeStarted = true

            transitionController.beginCrossfade(
                from: activeDeck.mixer,
                to: standbyDeck.mixer,
                duration: min(crossfadeDuration, remaining)
            ) { [weak self] in
                self?.promoteStandbyDeck()
            }
        } catch {
            lastError = "╨Э╨╡ ╤Г╨┤╨░╨╗╨╛╤Б╤М ╨╜╨░╤З╨░╤В╤М Crossfade: \(error.localizedDescription)"
        }
    }

    private func promoteStandbyDeck() {
        guard standbyPrepared,
              let index = currentQueueIndex,
              queueTracks.indices.contains(index + 1) else {
            return
        }

        let outgoingDeck = activeDeck

        activeIsA.toggle()

        outgoingDeck.stop()
        outgoingDeck.setVolume(0)
        activeDeck.setVolume(1)

        currentQueueIndex = index + 1
        currentTrack = queueTracks[index + 1]

        duration = activeDeck.duration
        currentTime = 0

        standbyPrepared = false
        standbyScheduledForGapless = false
        crossfadeStarted = false
        standbyTrackID = nil

        replayGainAnalysis = replayGainStore.analysis(for: currentTrack!.url)
        applyReplayGain()

        recordPlayback(currentTrack!)
        isPlaying = activeDeck.isPlaying

        updateNowPlayingInfo(force: true)
    }

    // MARK: - Track completion

    private func handleTrackFinished() {
        guard activeDeck.audioFile != nil else { return }

        currentTime = duration

        if standbyPrepared && (standbyScheduledForGapless || crossfadeStarted) {
            if transitionController.isTransitioning {
                return
            }

            promoteStandbyDeck()
            return
        }

        if canGoNext {
            next()
        } else {
            isPlaying = false
            updateNowPlayingInfo(force: true)
        }
    }

    // MARK: - Progress

    private func updateProgress() {
        guard isPlaying,
              activeDeck.audioFile != nil,
              duration > 0 else {
            return
        }

        if let deckTime = activeDeck.currentTime() {
            currentTime = min(duration, max(0, deckTime))
        }

        let remaining = max(0, duration - currentTime)

        if canGoNext {
            prepareStandbyDeck()

            if crossfadeEnabled {
                beginCrossfadeIfNeeded(remaining: remaining)
            } else if gaplessEnabled {
                scheduleGaplessTransition(remaining: remaining)
            }
        }

        updateNowPlayingInfo()
    }
}
