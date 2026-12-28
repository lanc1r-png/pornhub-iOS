import UIKit
import AVFoundation

/// One playing item and, when resources allow, one silent, paused preroll.
/// Cells never create players, own player items, or start playback themselves.
final class ReelsPlaybackController {
    enum State: Equatable {
        case inactive, loading, buffering, playing, paused, failed
    }

    private final class Slot {
        let request: ReelPlaybackRequest
        let stream: ReelStream
        let item: AVPlayerItem
        let player: AVPlayer
        var onChange: (() -> Void)?
        var onEnded: (() -> Void)?
        var didPreroll = false
        private var closed = false
        private var statusObservation: NSKeyValueObservation?
        private var controlObservation: NSKeyValueObservation?
        private var endObserver: NSObjectProtocol?

        init(request: ReelPlaybackRequest, stream: ReelStream) {
            self.request = request
            self.stream = stream
            item = AVPlayerItem(url: stream.url)
            item.preferredForwardBufferDuration = 4
            player = AVPlayer(playerItem: item)
            player.automaticallyWaitsToMinimizeStalling = true
            player.isMuted = true
            statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.onChange?() }
            }
            controlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.onChange?() }
            }
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                                  object: item, queue: .main) { [weak self] _ in
                self?.onEnded?()
            }
        }

        func close() {
            guard !closed else { return }
            closed = true
            onChange = nil
            onEnded = nil
            statusObservation?.invalidate()
            statusObservation = nil
            controlObservation?.invalidate()
            controlObservation = nil
            if let endObserver = endObserver { NotificationCenter.default.removeObserver(endObserver) }
            endObserver = nil
            player.pause()
            player.cancelPendingPrerolls()
            item.cancelPendingSeeks()
            player.replaceCurrentItem(with: nil)
        }

        deinit { close() }
    }

    private var active: Slot?
    private var prepared: Slot?
    private var nextRequest: ReelPlaybackRequest?
    private var preloadWork: DispatchWorkItem?
    private var timeoutWork: DispatchWorkItem?
    private var timeoutID: UUID?
    private var progressObserver: Any?
    private var generation = 0
    private var manuallyPaused = false
    private var suspended = true
    private var holding = false
    private var scrubbing = false
    private var seeking = false
    private var seekID: UUID?
    private var preparedToPlay = false
    private var failed = false
    private var memoryRestrictedUntil = Date.distantPast
    private var suspendedSnapshot: (identifier: String, position: Double, paused: Bool)?
    private var playRequested = false
    private let audioOwner = UUID()
    private var failedPreload: ReelPlaybackRequest?
    private var pendingPosition: Double = 0
    private var audioOn = true

    private(set) var state: State = .inactive
    var player: AVPlayer? { active?.player }
    var identifier: String? { active?.request.identifier }
    var quality: ReelQuality? { active?.stream.quality }
    var onPlayer: ((AVPlayer?, ReelQuality?) -> Void)?
    var onState: ((State) -> Void)?
    var onProgress: ((Double, Double?) -> Void)?

    private var wantsPlayback: Bool { !suspended && !manuallyPaused && !holding && !scrubbing && !failed }
    private var canPreload: Bool {
        let thermal = ProcessInfo.processInfo.thermalState
        return PlaybackPreferences.current.reelPreload && ReelPlaybackPolicy.canPreload(lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                                             thermallyConstrained: thermal == .serious || thermal == .critical,
                                             memoryRestricted: Date() < memoryRestrictedUntil)
    }

    func select(_ request: ReelPlaybackRequest, next: ReelPlaybackRequest?) {
        if active?.request == request {
            if nextRequest != next {
                discardPreload()
                failedPreload = nil
            }
            nextRequest = next
            applyPlayback()
            schedulePreload()
            return
        }
        let sameVideo = active?.request.identifier == request.identifier
        let snapshot = suspendedSnapshot
        let restored = snapshot?.identifier == request.identifier
        let position = sameVideo ? currentPosition : (restored ? snapshot?.position ?? 0 : 0)
        let paused = sameVideo ? manuallyPaused : (restored ? snapshot?.paused ?? false : false)
        suspendedSnapshot = nil
        // Promote the warmed next slot BEFORE assigning the next-next request.
        let warmed = prepared?.request == request && prepared?.item.status != .failed ? prepared : nil
        if let warmed = warmed {
            prepared = nil
            preloadWork?.cancel()
            preloadWork = nil
            warmed.player.cancelPendingPrerolls()
        } else {
            discardPreload()
        }
        nextRequest = next
        failedPreload = nil
        replaceActive(request: request, stream: request.primary, warmed: warmed, position: position, paused: paused)
    }

    private func replaceActive(request: ReelPlaybackRequest, stream: ReelStream, warmed: Slot? = nil,
                               position: Double, paused: Bool) {
        releaseActive()
        generation += 1
        pendingPosition = position.isFinite ? max(0, position) : 0
        manuallyPaused = paused
        holding = false
        scrubbing = false
        seeking = false
        preparedToPlay = false
        failed = false
        let slot = warmed ?? Slot(request: request, stream: stream)
        active = slot
        slot.player.isMuted = !audioOn
        slot.onChange = { [weak self, weak slot] in
            guard let self = self, let slot = slot else { return }
            self.handleChange(slot)
        }
        slot.onEnded = { [weak self, weak slot] in
            guard let self = self, let slot = slot, self.active === slot else { return }
            self.loop(slot)
        }
        progressObserver = slot.player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self, weak slot] time in
            guard let self = self, let slot = slot, self.active === slot, !self.scrubbing, !self.suspended, !self.seeking else { return }
            let duration = slot.item.duration.seconds
            self.onProgress?(time.seconds.isFinite ? time.seconds : 0, duration.isFinite && duration > 0 ? duration : nil)
        }
        onPlayer?(slot.player, slot.stream.quality)
        onProgress?(pendingPosition, nil)
        handleChange(slot)
    }

    private var currentPosition: Double {
        guard let slot = active, preparedToPlay, !seeking else { return pendingPosition }
        let time = slot.player.currentTime().seconds
        return time.isFinite ? max(0, time) : 0
    }

    private func handleChange(_ slot: Slot) {
        if slot === prepared {
            if slot.item.status == .failed {
                failedPreload = slot.request
                discardPreload()
            } else if slot.item.status == .readyToPlay, !slot.didPreroll, wantsPlayback, canPreload {
                slot.didPreroll = true
                // Preroll primes decoding without ever starting this player's audio/video.
                slot.player.preroll(atRate: 1) { _ in }
            }
            return
        }
        guard slot === active, !failed else { return }
        if slot.item.status == .failed {
            failOrFallback(slot)
            return
        }
        if slot.item.status == .readyToPlay, !preparedToPlay {
            preparedToPlay = true
            let duration = slot.item.duration.seconds
            let target = duration.isFinite && duration > 0 && pendingPosition >= duration ? 0 : pendingPosition
            if target > 0.5 {
                seek(slot, to: target)
                return
            }
        }
        applyPlayback()
    }

    private func applyPlayback() {
        guard let slot = active else { emit(.inactive); return }
        if suspended {
            pausePlayer()
            cancelTimeout()
            emit(.inactive)
            return
        }
        if failed { emit(.failed); return }
        if !wantsPlayback {
            pausePlayer()
            cancelTimeout()
            emit(.paused)
            return
        }
        if !preparedToPlay || seeking {
            emit(.loading)
            armTimeout()
            return
        }
        if audioOn { PlaybackAudioSession.shared.begin(owner: audioOwner) }
        else { PlaybackAudioSession.shared.end(owner: audioOwner) }
        if !playRequested {
            playRequested = true
            slot.player.play()
        }
        switch slot.player.timeControlStatus {
        case .playing:
            cancelTimeout()
            emit(.playing)
            schedulePreload()
        case .waitingToPlayAtSpecifiedRate, .paused:
            emit(.buffering)
            armTimeout()
        @unknown default:
            emit(.buffering)
            armTimeout()
        }
    }

    private func pausePlayer() {
        playRequested = false
        active?.player.pause()
        PlaybackAudioSession.shared.end(owner: audioOwner)
    }

    func resume() {
        suspended = false
        applyPlayback()
    }

    func suspend() {
        suspended = true
        holding = false
        scrubbing = false
        pausePlayer()
        cancelTimeout()
        discardPreload()
        emit(.inactive)
    }

    /// Paging pauses the old clip but retains an already prepared next item.
    /// Full-screen departure/background uses suspend(), which releases it.
    func suspendForPaging() {
        suspended = true
        holding = false
        scrubbing = false
        pausePlayer()
        cancelTimeout()
        preloadWork?.cancel()
        preloadWork = nil
        emit(.inactive)
    }

    func togglePause() {
        guard !suspended, active != nil, !failed else { return }
        manuallyPaused.toggle()
        if manuallyPaused { discardPreload() }
        applyPlayback()
    }

    func pauseManually() {
        manuallyPaused = true
        applyPlayback()
        discardPreload()
    }

    func setHeld(_ held: Bool) {
        guard !suspended else { return }
        holding = held
        applyPlayback()
    }

    func setAudio(_ enabled: Bool) {
        audioOn = enabled
        active?.player.isMuted = !enabled
        prepared?.player.isMuted = true
        if enabled, wantsPlayback, preparedToPlay, !seeking { PlaybackAudioSession.shared.begin(owner: audioOwner) }
        else { PlaybackAudioSession.shared.end(owner: audioOwner) }
    }

    func beginScrubbing() {
        guard !suspended, preparedToPlay, !failed else { return }
        scrubbing = true
        pausePlayer()
        cancelTimeout()
    }

    func endScrubbing(fraction: Double?) {
        guard scrubbing else { return }
        scrubbing = false
        guard let slot = active, let fraction = fraction, fraction.isFinite,
              slot.item.duration.seconds.isFinite, slot.item.duration.seconds > 0 else {
            applyPlayback()
            return
        }
        let duration = slot.item.duration.seconds
        seek(slot, to: min(max(0, fraction), 1) * max(0, duration - 0.04))
    }

    private func seek(_ slot: Slot, to seconds: Double) {
        guard seconds.isFinite, slot === active else { return }
        seeking = true
        pendingPosition = seconds
        let token = generation
        let id = UUID()
        seekID = id
        pausePlayer()
        slot.item.cancelPendingSeeks()
        slot.player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                         toleranceBefore: CMTime(seconds: 0.1, preferredTimescale: 600),
                         toleranceAfter: CMTime(seconds: 0.1, preferredTimescale: 600)) { [weak self, weak slot] _ in
            DispatchQueue.main.async {
                guard let self = self, let slot = slot, self.active === slot, self.generation == token, self.seekID == id else { return }
                self.seekID = nil
                self.seeking = false
                self.cancelTimeout()
                let duration = slot.item.duration.seconds
                self.onProgress?(self.currentPosition, duration.isFinite && duration > 0 ? duration : nil)
                self.applyPlayback()
            }
        }
        applyPlayback()
    }

    private func loop(_ slot: Slot) {
        guard slot === active, !failed else { return }
        seek(slot, to: 0)
    }

    /// A render surface can report missing frames even when the timebase runs.
    func displayTimedOut(player: AVPlayer) {
        guard !suspended, wantsPlayback, let slot = active, slot.player === player else { return }
        failOrFallback(slot)
    }

    func retry() {
        guard !suspended, let slot = active else { return }
        let request = slot.request
        let position = currentPosition
        discardPreload()
        replaceActive(request: request, stream: request.primary, position: position, paused: false)
    }

    private func failOrFallback(_ slot: Slot) {
        guard slot === active, !failed else { return }
        let position = currentPosition
        if let fallback = slot.request.fallback, fallback.url != slot.stream.url,
           slot.stream.url == slot.request.primary.url, !suspended, !manuallyPaused {
            discardPreload()
            replaceActive(request: slot.request, stream: fallback, position: position, paused: false)
            return
        }
        failed = true
        seekID = nil
        seeking = false
        pausePlayer()
        slot.item.cancelPendingSeeks()
        cancelTimeout()
        discardPreload()
        emit(suspended ? .inactive : .failed)
    }

    private func armTimeout() {
        guard timeoutWork == nil, !suspended, wantsPlayback else { return }
        let id = UUID()
        let token = generation
        timeoutID = id
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.timeoutID == id, self.generation == token, let slot = self.active else { return }
            self.timeoutWork = nil
            self.timeoutID = nil
            self.failOrFallback(slot)
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: work)
    }

    private func cancelTimeout() {
        timeoutWork?.cancel()
        timeoutWork = nil
        timeoutID = nil
    }

    private func schedulePreload() {
        guard wantsPlayback, state == .playing, canPreload, prepared == nil, preloadWork == nil,
              let next = nextRequest, next != failedPreload, next.identifier != identifier else { return }
        let token = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.preloadWork = nil
            guard self.generation == token, self.nextRequest == next, self.wantsPlayback,
                  self.state == .playing, self.canPreload, self.prepared == nil else { return }
            let slot = Slot(request: next, stream: next.primary)
            self.prepared = slot
            slot.onChange = { [weak self, weak slot] in
                if let slot = slot { self?.handleChange(slot) }
            }
            self.handleChange(slot)
        }
        preloadWork = work
        // Warm the next clip only after the current clip is actually playing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    func refreshBudget() {
        if !canPreload { discardPreload() }
        else { schedulePreload() }
    }

    func restrictMemory() {
        memoryRestrictedUntil = Date().addingTimeInterval(60)
        discardPreload()
        if suspended, let slot = active {
            suspendedSnapshot = (slot.request.identifier, currentPosition, manuallyPaused)
            generation += 1
            releaseActive()
            onPlayer?(nil, nil)
            emit(.inactive)
        }
    }

    private func discardPreload() {
        preloadWork?.cancel()
        preloadWork = nil
        prepared?.close()
        prepared = nil
    }

    private func releaseActive() {
        cancelTimeout()
        seekID = nil
        if let observer = progressObserver { active?.player.removeTimeObserver(observer) }
        progressObserver = nil
        pausePlayer()
        active?.close()
        active = nil
    }

    func reset() {
        generation += 1
        discardPreload()
        releaseActive()
        nextRequest = nil
        suspendedSnapshot = nil
        failedPreload = nil
        manuallyPaused = false
        holding = false
        scrubbing = false
        seeking = false
        failed = false
        preparedToPlay = false
        pendingPosition = 0
        onPlayer?(nil, nil)
        onProgress?(0, nil)
        emit(.inactive)
    }

    private func emit(_ state: State) {
        guard self.state != state else { return }
        self.state = state
        onState?(state)
    }

    deinit {
        discardPreload()
        releaseActive()
    }
}
