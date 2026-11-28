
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

    // MARK: - Audio engine

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let gainStage: AVAudioUnitEQ
    private let equalizer: AVAudioUnitEQ

    private let historyStore = PlaybackHistoryStore()
    private let replayGainStore = ReplayGainStore()

    private var audioFile: AVAudioFile?
    private var scheduleGeneration = 0
    private var analysisGeneration = 0
    private var scheduledStartFrame: AVAudioFramePosition = 0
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
            band.bandwidth = 1.0
            band.gain = 0
            band.bypass = false
        }

        gainStage.globalGain = 0

        engine.attach(playerNode)
        engine.attach(gainStage)
        engine.attach(equalizer)

        engine.connect(playerNode, to: gainStage, format: nil)
        engine.connect(gainStage, to: equalizer, format: nil)
        engine.connect(equalizer, to: engine.mainMixerNode, format: nil)

        do {
            try configureAudioSession()
            try engine.start()
        } catch {
            lastError = "Не удалось запустить аудиодвижок: \(error.localizedDescription)"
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

            if playerNode.isPlaying {
                playerNode.pause()
            }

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

            if playerNode.isPlaying {
                playerNode.pause()
            }

            isPlaying = false
            updateNowPlayingInfo(force: true)
        }
    }

    private func resumeAfterSystemEvent() {
        guard audioFile != nil else { return }

        do {
            try configureAudioSession()

            if !engine.isRunning {
                try engine.start()
            }

            if duration > 0 && currentTime >= duration {
                scheduleGeneration += 1
                playerNode.stop()
                currentTime = 0
                schedule(from: 0, generation: scheduleGeneration)
            }

            playerNode.play()
            isPlaying = true
            lastError = nil
            updateNowPlayingInfo(force: true)
        } catch {
            isPlaying = false
            lastError = "Не удалось возобновить воспроизведение: \(error.localizedDescription)"
            updateNowPlayingInfo(force: true)
        }
    }

    // MARK: - Media Controls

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

        updateNowPlayingInfo(force: true)
    }

    private func shuffleUpcomingTracks() {
        let startIndex = currentQueueIndex.map { $0 + 1 } ?? 0

        guard startIndex < queueTracks.count else { return }

        let upcoming = Array(queueTracks[startIndex...])
        let recentIDs = Set(
            playbackHistory.prefix(8).map { $0.trackID }
        )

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
        scheduleGeneration += 1
        playerNode.stop()

        audioFile = nil
        currentTrack = nil
        replayGainAnalysis = nil
        currentTime = 0
        duration = 0
        scheduledStartFrame = 0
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
        guard audioFile != nil, !playerNode.isPlaying else { return }

        do {
            try configureAudioSession()

            if !engine.isRunning {
                try engine.start()
            }

            if duration > 0 && currentTime >= duration {
                scheduleGeneration += 1
                playerNode.stop()
                currentTime = 0
                schedule(from: 0, generation: scheduleGeneration)
            }

            playerNode.play()
            isPlaying = true
            lastError = nil
            updateNowPlayingInfo(force: true)
        } catch {
            isPlaying = false
            lastError = "Ошибка запуска воспроизведения: \(error.localizedDescription)"
            updateNowPlayingInfo(force: true)
        }
    }

    func pausePlayback() {
        guard playerNode.isPlaying else {
            isPlaying = false
            updateNowPlayingInfo(force: true)
            return
        }

        updateProgress()
        playerNode.pause()
        isPlaying = false
        updateNowPlayingInfo(force: true)
    }

    func togglePlayback() {
        if playerNode.isPlaying {
            pausePlayback()
        } else {
            playback()
        }
    }

    func seek(to seconds: TimeInterval) {
        guard let file = audioFile else { return }

        let wasPlaying = playerNode.isPlaying
        let safeSeconds = max(0, min(seconds, duration))
        let sampleRate = file.processingFormat.sampleRate

        guard sampleRate > 0 else { return }

        let targetFrame = AVAudioFramePosition(safeSeconds * sampleRate)

        scheduleGeneration += 1
        playerNode.stop()
        currentTime = safeSeconds

        guard targetFrame < file.length else {
            scheduledStartFrame = file.length
            currentTime = duration
            isPlaying = false
            updateNowPlayingInfo(force: true)
            return
        }

        schedule(from: targetFrame, generation: scheduleGeneration)

        if wasPlaying {
            do {
                try configureAudioSession()
                if !engine.isRunning { try engine.start() }
                playerNode.play()
                isPlaying = true
            } catch {
                isPlaying = false
                lastError = "Ошибка перемотки: \(error.localizedDescription)"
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
            lastError = "Сначала выберите трек для анализа."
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
                    self.lastError = "Не удалось проанализировать трек: \(error.localizedDescription)"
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

        scheduleGeneration += 1
        let generation = scheduleGeneration

        playerNode.stop()
        isPlaying = false

        let track = queueTracks[index]

        do {
            let file = try AVAudioFile(forReading: track.url)
            let sampleRate = file.processingFormat.sampleRate

            guard sampleRate > 0 else {
                throw NSError(
                    domain: "AUREL.AudioPlayer",
                    code: 1,
                    userInfo: [
                        NSLocalizedDescriptionKey: "Некорректная частота дискретизации."
                    ]
                )
            }

            audioFile = file
            currentTrack = track
            duration = Double(file.length) / sampleRate
            currentTime = 0
            scheduledStartFrame = 0

            replayGainAnalysis = replayGainStore.analysis(for: track.url)
            applyReplayGain()

            schedule(from: 0, generation: generation)

            if autoplay {
                try configureAudioSession()
                if !engine.isRunning { try engine.start() }
                playerNode.play()
                isPlaying = true
                recordPlayback(track)
            }

            lastError = nil
            updateNowPlayingInfo(force: true)
        } catch {
            audioFile = nil
            isPlaying = false
            currentTime = 0
            duration = 0
            replayGainAnalysis = nil
            applyReplayGain()

            lastError = """
            Не удалось открыть аудиофайл.
            Возможно, формат не поддерживается: \(error.localizedDescription)
            """

            updateNowPlayingInfo(force: true)
        }
    }

    // MARK: - Audio scheduling

    private func schedule(
        from frame: AVAudioFramePosition,
        generation: Int
    ) {
        guard let file = audioFile else { return }

        let safeFrame = max(0, min(frame, file.length))
        let remainingFrames = file.length - safeFrame

        guard remainingFrames > 0 else {
            isPlaying = false
            updateNowPlayingInfo(force: true)
            return
        }

        scheduledStartFrame = safeFrame

        let frameCount = AVAudioFrameCount(
            min(Int64(UInt32.max), remainingFrames)
        )

        playerNode.scheduleSegment(
            file,
            startingFrame: safeFrame,
            frameCount: frameCount,
            at: nil,
            completionCallbackType: .dataPlayedBack
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self,
                      self.scheduleGeneration == generation else { return }

                self.handleTrackFinished()
            }
        }
    }

    private func handleTrackFinished() {
        guard audioFile != nil else { return }

        currentTime = duration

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
              let file = audioFile,
              duration > 0 else { return }

        guard
            let renderTime = playerNode.lastRenderTime,
            let playerTime = playerNode.playerTime(forNodeTime: renderTime),
            playerTime.isSampleTimeValid
        else { return }

        let fileSampleRate = file.processingFormat.sampleRate
        let playerSampleRate = playerTime.sampleRate

        guard fileSampleRate > 0, playerSampleRate > 0 else { return }

        let segmentStartTime = Double(scheduledStartFrame) / fileSampleRate
        let elapsedTime = Double(max(0, playerTime.sampleTime)) / playerSampleRate

        currentTime = min(
            duration,
            max(0, segmentStartTime + elapsedTime)
        )

        updateNowPlayingInfo()
    }
}
