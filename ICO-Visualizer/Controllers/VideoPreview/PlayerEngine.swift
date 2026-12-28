import UIKit
import AVFoundation

/// AVFoundation lifecycle and playback state. All public methods and callbacks run on the main queue.
final class PlayerEngine {
    enum State: Equatable {
        case idle, loading, switching, buffering, playing, paused, ended
        case failed(message: String, canUseWeb: Bool)
    }

    let player = AVPlayer()
    private(set) var options: [StreamOption] = []
    private(set) var currentOption: StreamOption?
    private(set) var state: State = .idle
    var onState: ((State) -> Void)?
    var onOptions: (() -> Void)?
    var onPlaybackProgress: ((Double, Bool) -> Void)?

    private var identifier: String?
    private var request: RequestHandle?
    private var generation = 0
    private var statusObservation: NSKeyValueObservation?
    private var controlObservation: NSKeyValueObservation?
    private var timeObserver: Any?
    private var itemObserver: NSObjectProtocol?
    private var sessionObservers: [NSObjectProtocol] = []
    private var timeout: DispatchWorkItem?
    private var timeoutID: UUID?
    private var seekID: UUID?
    private let audioOwner = UUID()
    private var pendingPosition: Double = 0
    private var wantsPlay = true
    private var seeking = false
    private var lastSaved: Double?
    private var started = false
    private var completed = false
    private var canRecordPosition = false
    private var actuallyPlayed = false

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        player.allowsExternalPlayback = true
        controlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.updateControlState() }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 15, preferredTimescale: 600), queue: .main) { [weak self] _ in
            self?.savePosition()
        }
        let center = NotificationCenter.default
        sessionObservers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            self?.pause()
        })
        sessionObservers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            self?.pause()
        })
    }

    func load(identifier: String, resume: Double? = nil, autoplay: Bool = true) {
        stop()
        self.identifier = identifier
        pendingPosition = resume ?? (PlaybackPreferences.current.rememberPosition ? PlaybackResumeStore.shared.position(for: identifier) : nil) ?? 0
        wantsPlay = autoplay
        generation += 1
        let token = generation
        emit(.loading)
        armTimeout(token: token)
        request = VideoScraper.loadMedia(viewKey: identifier) { [weak self] options in
            guard let self = self, self.generation == token else { return }
            self.request = nil
            self.options = options
            let saved = PlaybackPreferences.current.preferredQuality
            guard let height = PlaybackPolicy.preferredHeight(available: options.map { $0.height }, preference: saved,
                                                              lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled),
                  let option = options.first(where: { $0.height == height }) else {
                self.fail("Native player unavailable".localized, canUseWeb: true)
                return
            }
            self.replace(with: option, position: self.pendingPosition, autoplay: self.wantsPlay, switching: false)
        }
    }

    func select(_ option: StreamOption) {
        guard options.contains(option), currentOption != option else { return }
        let position = (seeking || player.currentItem?.status != .readyToPlay) ? pendingPosition : max(0, player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0)
        let autoplay: Bool
        if case .failed = state { autoplay = true }
        else { autoplay = (seeking || !started) ? wantsPlay : player.timeControlStatus != .paused }
        savePosition()
        PlaybackPreferences.current.preferredQuality = option.height
        replace(with: option, position: position, autoplay: autoplay, switching: true)
    }

    private func replace(with option: StreamOption, position: Double, autoplay: Bool, switching: Bool) {
        invalidateItem()
        generation += 1
        let token = generation
        player.pause()
        PlaybackAudioSession.shared.end(owner: audioOwner)
        wantsPlay = autoplay
        started = false
        completed = false
        canRecordPosition = false
        pendingPosition = position.isFinite ? max(0, position) : 0
        currentOption = option
        emit(switching ? .switching : .loading)
        onOptions?()

        let headers = ["User-Agent": VideoExtras.userAgent, "Referer": "https://www.pornhub.com/"]
        let asset = AVURLAsset(url: option.url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        // Keep adaptive HLS adaptive. A fixed quality retains the exact selected stream.
        player.replaceCurrentItem(with: item)
        itemObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            guard let self = self, self.generation == token else { return }
            self.completed = true
            self.canRecordPosition = false
            self.wantsPlay = false
            self.cancelTimeout()
            PlaybackAudioSession.shared.end(owner: self.audioOwner)
            if PlaybackPreferences.current.rememberPosition, let identifier = self.identifier {
                PlaybackResumeStore.shared.record(identifier: identifier, position: nil)
            }
            if self.actuallyPlayed { self.onPlaybackProgress?(self.resumePosition, true) }
            self.emit(.ended)
        }
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self, weak item] _, _ in
            DispatchQueue.main.async {
                guard let self = self, let item = item, self.generation == token,
                      self.player.currentItem === item else { return }
                if item.status == .failed {
                    self.fail("Native player unavailable".localized, canUseWeb: true)
                } else if item.status == .readyToPlay, !self.started {
                    self.prepareReadyItem(item)
                }
            }
        }
        armTimeout(token: token)
    }

    private func prepareReadyItem(_ item: AVPlayerItem) {
        started = true
        let duration = item.duration.seconds
        let target: Double
        if duration.isFinite && duration > 0 {
            target = pendingPosition >= duration ? 0 : min(pendingPosition, max(0, duration - 1))
        } else {
            target = pendingPosition
        }
        if target >= 0.5 {
            performSeek(to: target)
        } else {
            canRecordPosition = true
            cancelTimeout()
            if wantsPlay { play() } else { emit(.paused) }
        }
    }

    func play() {
        wantsPlay = true
        guard started, !seeking, player.currentItem?.status == .readyToPlay else { return }
        if completed {
            completed = false
            performSeek(to: 0)
            return
        }
        PlaybackAudioSession.shared.begin(owner: audioOwner)
        player.play()
        if player.timeControlStatus == .paused {
            emit(.buffering)
            armTimeout(token: generation)
        } else {
            updateControlState()
        }
    }

    func pause() {
        wantsPlay = false
        player.pause()
        PlaybackAudioSession.shared.end(owner: audioOwner)
        savePosition()
        if started && !seeking {
            cancelTimeout()
            if case .failed = state { return }
            if !completed { emit(.paused) }
        }
    }

    func togglePlayback() {
        if completed || !wantsPlay { play() } else { pause() }
    }

    func seek(by seconds: Double) {
        guard started, let item = player.currentItem, item.status == .readyToPlay else { return }
        let base = seeking ? pendingPosition : player.currentTime().seconds
        guard let target = PlaybackPolicy.seekTarget(base: base, delta: seconds, duration: item.duration.seconds) else { return }
        completed = false
        performSeek(to: target)
    }

    private func performSeek(to target: Double) {
        guard let item = player.currentItem, target.isFinite else { return }
        seeking = true
        pendingPosition = target
        let token = generation
        let id = UUID()
        seekID = id
        player.pause()
        PlaybackAudioSession.shared.end(owner: audioOwner)
        item.cancelPendingSeeks()
        armTimeout(token: token)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: CMTime(seconds: 0.25, preferredTimescale: 600),
                    toleranceAfter: CMTime(seconds: 0.25, preferredTimescale: 600)) { [weak self, weak item] finished in
            DispatchQueue.main.async {
                guard let self = self, let item = item, self.generation == token,
                      self.seekID == id, self.player.currentItem === item else { return }
                self.seekID = nil
                self.seeking = false
                self.canRecordPosition = finished
                self.cancelTimeout()
                if self.wantsPlay { self.play() } else { self.emit(.paused) }
            }
        }
    }

    var momentPosition: Double? {
        guard started, !seeking, player.currentItem?.status == .readyToPlay else { return nil }
        let seconds = player.currentTime().seconds
        guard seconds.isFinite, seconds >= 0 else { return nil }
        let duration = player.currentItem?.duration.seconds ?? .nan
        return duration.isFinite && duration > 0 ? min(seconds, max(0, duration - 0.5)) : seconds
    }

    var resumePosition: Double {
        if seeking || !started { return pendingPosition }
        let time = player.currentTime().seconds
        return time.isFinite ? max(0, time) : pendingPosition
    }

    func savePosition() {
        guard canRecordPosition, started, !seeking, !completed, let identifier = identifier else { return }
        let time = player.currentTime().seconds
        guard time.isFinite, lastSaved.map({ abs($0 - time) >= 1 }) ?? true else { return }
        let duration = player.currentItem?.duration.seconds
        lastSaved = time
        if PlaybackPreferences.current.rememberPosition {
            PlaybackResumeStore.shared.record(identifier: identifier, position: PlaybackPolicy.resumablePosition(time, duration: duration))
        }
        if actuallyPlayed { onPlaybackProgress?(time, false) }
    }

    private func updateControlState() {
        guard started, !seeking, player.currentItem?.status == .readyToPlay else { return }
        if case .failed = state { return }
        if completed {
            let time = player.currentTime().seconds
            let duration = player.currentItem?.duration.seconds ?? .nan
            guard player.timeControlStatus != .paused, time.isFinite, duration.isFinite, time < duration - 1 else { return }
            completed = false
            canRecordPosition = true
        }
        switch player.timeControlStatus {
        case .playing:
            PlaybackAudioSession.shared.begin(owner: audioOwner)
            actuallyPlayed = true
            canRecordPosition = true
            wantsPlay = true
            cancelTimeout()
            emit(.playing)
        case .paused:
            PlaybackAudioSession.shared.end(owner: audioOwner)
            wantsPlay = false
            cancelTimeout()
            savePosition()
            emit(.paused)
        case .waitingToPlayAtSpecifiedRate:
            PlaybackAudioSession.shared.begin(owner: audioOwner)
            wantsPlay = true
            if state != .buffering || timeout == nil {
                emit(.buffering)
                armTimeout(token: generation)
            }
        @unknown default: break
        }
    }

    private func armTimeout(token: Int) {
        cancelTimeout()
        let id = UUID()
        timeoutID = id
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.generation == token, self.timeoutID == id else { return }
            self.fail("Playback timed out".localized, canUseWeb: false)
        }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: work)
    }

    private func cancelTimeout() { timeout?.cancel(); timeout = nil; timeoutID = nil }

    private func fail(_ message: String, canUseWeb: Bool) {
        savePosition()
        let position = resumePosition
        generation += 1
        request?.cancel()
        request = nil
        invalidateItem()
        pendingPosition = position
        started = false
        canRecordPosition = false
        wantsPlay = false
        player.pause()
        PlaybackAudioSession.shared.end(owner: audioOwner)
        player.replaceCurrentItem(with: nil)
        emit(.failed(message: message, canUseWeb: canUseWeb))
    }

    private func emit(_ state: State) {
        guard self.state != state else { return }
        self.state = state
        onState?(state)
    }

    private func invalidateItem() {
        statusObservation?.invalidate()
        statusObservation = nil
        if let observer = itemObserver { NotificationCenter.default.removeObserver(observer) }
        itemObserver = nil
        cancelTimeout()
        seekID = nil
        player.currentItem?.cancelPendingSeeks()
        seeking = false
    }

    func stop() {
        savePosition()
        generation += 1
        request?.cancel()
        request = nil
        invalidateItem()
        player.pause()
        PlaybackAudioSession.shared.end(owner: audioOwner)
        player.replaceCurrentItem(with: nil)
        identifier = nil
        options = []
        currentOption = nil
        lastSaved = nil
        pendingPosition = 0
        started = false
        completed = false
        canRecordPosition = false
        actuallyPlayed = false
        emit(.idle)
    }

    deinit {
        request?.cancel()
        statusObservation?.invalidate()
        controlObservation?.invalidate()
        timeout?.cancel()
        if let observer = timeObserver { player.removeTimeObserver(observer) }
        if let observer = itemObserver { NotificationCenter.default.removeObserver(observer) }
        sessionObservers.forEach { NotificationCenter.default.removeObserver($0) }
        player.pause()
        PlaybackAudioSession.shared.end(owner: audioOwner)
        player.replaceCurrentItem(with: nil)
    }
}
