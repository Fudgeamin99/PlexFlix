import SwiftUI
import AVKit
import MediaPlayer

// MARK: - Model

@MainActor
final class PlayerModel: ObservableObject {
    enum Panel { case none, audioSubs, quality, episodes, channels }

    struct Quality: Identifiable, Equatable {
        let id: String
        let label: String
        let kbps: Int?
        let resolution: String?

        static let all = [
            Quality(id: "original", label: "Original", kbps: nil, resolution: nil),
            Quality(id: "1080", label: "1080p · 12 Mbps", kbps: 12000, resolution: "1920x1080"),
            Quality(id: "720", label: "720p · 4 Mbps", kbps: 4000, resolution: "1280x720"),
            Quality(id: "480", label: "480p · 1.5 Mbps", kbps: 1500, resolution: "854x480"),
        ]
    }

    let player = AVPlayer()
    /// Owned here (not by the screen) so the mini player keeps going after the full-screen player closes.
    let playerLayer = AVPlayerLayer()
    private(set) var request: PlayRequest?

    @Published private(set) var pipActive = false
    @Published private(set) var pipSupported = AVPictureInPictureController.isPictureInPictureSupported()
    @Published var brightness: Double = Double(UIScreen.main.brightness)
    @Published var volume: Double = Double(AVAudioSession.sharedInstance().outputVolume)
    @Published var portrait = false
    @Published var showStats = false
    @Published private(set) var stats: [StatSection] = []
    @Published private(set) var statsPulse = false
    private var statsTask: Task<Void, Never>?
    private var serverInfo: [String: String] = [:]

    var onPiPStarted: (() -> Void)?
    var onPiPRestore: (() -> Void)?
    var onPiPStopped: (() -> Void)?

    weak var volumeSlider: UISlider?
    private var pip: AVPictureInPictureController?
    private var pipDelegate: PiPDelegate?
    private var volumeObservation: NSKeyValueObservation?
    private var savedBrightness: CGFloat?

    @Published private(set) var item: PlexItem?
    @Published var error: String?
    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = true
    @Published private(set) var duration: Double = 0
    @Published var scrubTime: Double = 0
    @Published private(set) var controlsVisible = true
    @Published var panel: Panel = .none
    @Published private(set) var quality = Quality.all[0]
    @Published private(set) var episodes: [PlexItem] = []
    @Published private(set) var showSkipIntro = false
    @Published private(set) var showNextUp = false
    @Published private(set) var badge = ""
    @Published private(set) var finished = false
    @Published private(set) var seekFlash: Int = 0   // -1 back, 1 forward, 0 none
    @Published private(set) var liveChannel: LiveChannel?
    @Published private(set) var channels: [LiveChannel] = []

    private var api: PlexServer?
    private var localFile: URL?
    private var session = UUID().uuidString
    private var isTranscode = false
    private var forceTranscode = false
    private var isScrubbing = false
    private var intro: (start: Double, end: Double)?
    private var credits: Double?
    private var lastReport = Date.distantPast
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var hideTask: Task<Void, Never>?
    private var flashTask: Task<Void, Never>?
    private var stopped = false
    private var liveSessionPath: String?
    private var liveDirectKey: String?
    private var triedDirect = false
    private var liveTask: Task<Void, Never>?

    var isLive: Bool { liveChannel != nil }

    init() {
        player.allowsExternalPlayback = true
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspect
        if pipSupported, let c = AVPictureInPictureController(playerLayer: playerLayer) {
            let d = PiPDelegate()
            d.model = self
            c.delegate = d
            c.canStartPictureInPictureAutomaticallyFromInline = true
            pip = c
            pipDelegate = d
        }
        volumeObservation = AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] s, _ in
            guard let model = self else { return }
            let v = Double(s.outputVolume)
            Task { @MainActor in if abs(model.volume - v) > 0.01 { model.volume = v } }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                                                      queue: .main) { [weak self] t in
            guard let model = self else { return }
            let secs = t.seconds
            Task { @MainActor in model.tick(secs) }
        }
    }

    // MARK: Text for the UI

    var title: String {
        if let ch = liveChannel { return ch.number.isEmpty ? ch.title : "\(ch.number)  \(ch.title)" }
        return item?.displayTitle ?? ""
    }

    var subtitle: String? {
        if let ch = liveChannel { return ch.now.map { "\($0.title) · \($0.timeRange)" } }
        guard let item else { return nil }
        if item.type == "episode" { return "\(item.episodeLabel) · \(item.title)" }
        return item.year.map { String($0) }
    }

    var audioStreams: [PlexStream] { streams(type: 2) }
    var subtitleStreams: [PlexStream] { streams(type: 3) }
    var selectedSubtitle: Int { subtitleStreams.first { $0.selected == true }?.id ?? 0 }
    var selectedAudio: Int? { audioStreams.first { $0.selected == true }?.id ?? audioStreams.first?.id }
    var isLocal: Bool { localFile != nil }

    var seasonEpisodes: [PlexItem] {
        guard let s = item?.parentIndex else { return episodes }
        return episodes.filter { $0.parentIndex == s }
    }

    var nextEpisode: PlexItem? {
        guard let item, let i = episodes.firstIndex(where: { $0.ratingKey == item.ratingKey }),
              i + 1 < episodes.count else { return nil }
        return episodes[i + 1]
    }

    private func streams(type: Int) -> [PlexStream] {
        item?.Media?.first?.Part?.first?.Stream?.filter { $0.streamType == type } ?? []
    }

    // MARK: Loading

    func start(_ req: PlayRequest, api: PlexServer?) async {
        guard item == nil, liveChannel == nil, !stopped else { return }
        request = req
        self.api = api
        localFile = req.localFile
        if let ch = req.live {
            channels = req.channels
            await tune(ch)
        } else if let item = req.item {
            await load(item, resumeAt: req.fromStart ? 0 : nil)
        }
    }

    // MARK: Live TV

    func tune(_ ch: LiveChannel) async {
        closePanel()
        await endLiveSession()
        liveChannel = ch
        error = nil
        isBuffering = true
        badge = "LIVE"
        triedDirect = false
        session = UUID().uuidString
        guard let api else { error = "Not connected to a server."; return }
        do {
            let t = try await api.tune(ch, session: session)
            guard !stopped, liveChannel?.id == ch.id else { return }
            liveSessionPath = t.sessionPath
            liveDirectKey = t.partKey
            guard let url = api.liveStreamURL(sessionPath: t.sessionPath, session: session) else {
                throw LiveError.tuneFailed
            }
            isTranscode = true
            play(url: url, start: 0)
        } catch {
            self.error = error.localizedDescription
            isBuffering = false
        }
    }

    private func endLiveSession() async {
        guard let path = liveSessionPath, let api else { return }
        liveSessionPath = nil
        player.pause()
        await api.endLive(sessionPath: path, session: session)
    }

    private func load(_ base: PlexItem, resumeAt: Double?) async {
        endSession()
        error = nil
        isBuffering = true
        showSkipIntro = false
        showNextUp = false
        intro = nil
        credits = nil

        var full = base
        if localFile == nil, let api, let m = try? await api.metadata(base.ratingKey, markers: true) {
            full = m
        }
        item = full
        duration = Double(full.duration ?? 0) / 1000
        for m in full.Marker ?? [] {
            guard let s = m.startTimeOffset else { continue }
            if m.type == "intro", let e = m.endTimeOffset { intro = (Double(s) / 1000, Double(e) / 1000) }
            if m.type == "credits", credits == nil { credits = Double(s) / 1000 }
        }
        if full.type == "episode", let show = full.grandparentRatingKey, let api,
           episodes.first?.grandparentRatingKey != show {
            episodes = (try? await api.allLeaves(show)) ?? []
        }

        var start = resumeAt ?? Double(full.viewOffset ?? 0) / 1000
        if duration > 0 && start > duration * 0.95 { start = 0 }
        startStream(at: start)
    }

    private func startStream(at start: Double) {
        guard let item else { return }
        session = UUID().uuidString
        let url: URL
        if let local = localFile {
            url = local
            isTranscode = false
            badge = "Downloaded"
        } else if let api, let s = api.streamURL(for: item, session: session, forceTranscode: forceTranscode,
                                                 maxKbps: quality.kbps, resolution: quality.resolution) {
            url = s.url
            isTranscode = s.transcode
            if !s.transcode {
                badge = "Direct Play"
            } else if quality.kbps == nil {
                badge = "Direct Stream"
            } else {
                badge = "Transcode · " + (quality.label.components(separatedBy: " ").first ?? "")
            }
        } else {
            error = "This item can't be played."
            return
        }

        play(url: url, start: start)

        // A few seconds in, ask the server what it actually decided so the badge is right without opening Playback info.
        if isTranscode {
            let started = session
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard let self, self.session == started, let api = self.api else { return }
                self.serverInfo = await api.sessionInfo(session: started)
                self.syncBadge()
            }
        }
    }

    /// The server can transcode a stream that was asked to copy (or the other way round), so once it says what it
    /// is doing, the badge follows it. Before this, the badge could say Direct Play while Playback info said Transcode.
    private func syncBadge() {
        guard !isLocal, !isLive, let v = serverInfo["ts.videoDecision"] else { return }
        if v == "transcode" {
            badge = quality.kbps == nil
                ? "Transcode"
                : "Transcode · " + (quality.label.components(separatedBy: " ").first ?? "")
        } else if v == "copy" {
            badge = "Direct Stream"
        }
    }

    private func play(url: URL, start: Double) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)

        let playerItem = AVPlayerItem(url: url)
        statusObservation = playerItem.observe(\.status, options: [.new]) { [weak self] it, _ in
            guard let model = self else { return }
            let status = it.status
            let message = it.error?.localizedDescription
            Task { @MainActor in model.statusChanged(status, message: message, start: start) }
        }
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime,
                                                             object: playerItem, queue: .main) { [weak self] _ in
            guard let model = self else { return }
            Task { @MainActor in model.didReachEnd() }
        }
        scrubTime = start
        player.replaceCurrentItem(with: playerItem)
    }

    private func statusChanged(_ status: AVPlayerItem.Status, message: String?, start: Double) {
        switch status {
        case .failed:
            if isLive, !triedDirect, let key = liveDirectKey, let u = api?.url(key, [], token: true) {
                triedDirect = true
                isTranscode = false
                play(url: u, start: 0)
                return
            }
            error = message ?? "Playback failed."
        case .readyToPlay:
            if let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 { duration = d }
            if start > 3 {
                player.seek(to: CMTime(seconds: start, preferredTimescale: 600),
                            toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                    guard let model = self else { return }
                    Task { @MainActor in model.player.play() }
                }
            } else {
                player.play()
            }
            poke()
        default:
            break
        }
    }

    /// Stats refresh on their own 1-second timer (not the playback clock), and ask the server every 3 seconds.
    func toggleStats() {
        showStats.toggle()
        statsTask?.cancel()
        if showStats {
            statsTask = Task { [weak self] in
                var n = 0
                while !Task.isCancelled {
                    guard let self else { return }
                    if n % 3 == 0, let api = self.api {
                        self.serverInfo = await api.sessionInfo(session: self.session)
                        self.syncBadge()
                    }
                    self.refreshStats()
                    n += 1
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }
        poke()
    }

    private func refreshStats() {
        var sections: [StatSection] = []
        var rows: [StatLine] = []
        func add(_ k: String, _ v: String?) { if let v, !v.isEmpty { rows.append(StatLine(label: k, value: v)) } }
        func section(_ t: String) {
            if !rows.isEmpty { sections.append(StatSection(title: t, rows: rows)) }
            rows = []
        }
        func mbps(_ bitsPerSecond: Double) -> String { String(format: "%.1f Mbps", bitsPerSecond / 1_000_000) }
        let s = serverInfo
        let m = item?.Media?.first
        let pi = player.currentItem
        let log = pi?.accessLog()?.events.last
        let now = player.currentTime().seconds

        // Playback
        add("State", isBuffering ? "Buffering" : (player.timeControlStatus == .playing ? "Playing" : "Paused"))
        if isLive {
            add("Channel", liveChannel.map { $0.number.isEmpty ? $0.title : "\($0.number)  \($0.title)" })
        } else if now.isFinite {
            add("Position", "\(timeString(now)) / \(timeString(duration))")
        }
        let decision: String
        if isLocal { decision = "Downloaded file" }
        else if let v = s["ts.videoDecision"] {
            decision = v == "transcode" ? "Transcode" : (v == "copy" ? "Direct Stream" : v.capitalized)
        } else { decision = isLive ? "Live TV" : badge }
        add("Decision", decision)
        if !isLive { add("Quality", quality.label) }
        add("Location", s["session.location"].map { $0 == "lan" ? "Local network" : "Remote" })
        section("Playback")

        // Video
        if let m {
            var parts: [String] = []
            if let c = m.videoCodec { parts.append(c.uppercased()) }
            if let w = m.width, let h = m.height { parts.append("\(w)×\(h)") } else if let r = m.videoResolution { parts.append(Int(r) != nil ? r + "p" : r.uppercased()) }
            if let f = m.videoFrameRate { parts.append(f) }
            if let b = m.bitrate, b > 0 { parts.append(String(format: "%.1f Mbps", Double(b) / 1000)) }
            add("Original", parts.joined(separator: " · "))
        }
        if let v = s["ts.videoCodec"] {
            let size = s["ts.width"].flatMap { w in s["ts.height"].map { "\(w)×\($0)" } }
            add("Server sends", [v.uppercased(), size].compactMap { $0 }.joined(separator: " · "))
        }
        if let size = pi?.presentationSize, size.width > 0 { add("On screen", "\(Int(size.width))×\(Int(size.height))") }
        if s["ts.transcodeHwDecoding"] != nil || s["ts.transcodeHwEncoding"] != nil {
            add("Hardware", "decode \(s["ts.transcodeHwDecodingTitle"] ?? s["ts.transcodeHwDecoding"] ?? "no") · encode \(s["ts.transcodeHwEncodingTitle"] ?? s["ts.transcodeHwEncoding"] ?? "no")")
        }
        section("Video")

        // Audio
        if let m {
            add("Original", [m.audioCodec?.uppercased(), m.audioChannels.map { "\($0) ch" }].compactMap { $0 }.joined(separator: " · "))
        }
        if let a = s["ts.audioCodec"] {
            let d = s["ts.audioDecision"].map { $0 == "copy" ? "copied" : $0 }
            add("Server sends", [a.uppercased(), s["ts.audioChannels"].map { "\($0) ch" }, d].compactMap { $0 }.joined(separator: " · "))
        }
        let sub = subtitleStreams.first { $0.selected == true }?.label
        add("Subtitles", sub ?? "Off")
        section("Audio & subtitles")

        // Transcoder
        if let speed = s["ts.speed"], let sp = Double(speed) {
            let throttled = s["ts.throttled"] == "1" || s["ts.throttled"] == "true"
            add("Speed", String(format: "%.1f×", sp) + (throttled ? " (throttled: far enough ahead)" : ""))
        }
        if let p = s["ts.progress"], let pv = Double(p) { add("Converted", String(format: "%.0f%%", pv)) }
        add("Container", s["ts.container"]?.uppercased())
        section("Transcoder")

        // Network
        if let api {
            add("Server", api.conn.name)
            add("Address", api.conn.baseURL.host)
        }
        if let b = s["session.bandwidth"], let kb = Double(b) { add("Bandwidth", mbps(kb * 1000)) }
        if let e = log {
            if e.observedBitrate > 0 { add("Download speed", mbps(e.observedBitrate)) }
            if e.indicatedBitrate > 0 { add("Stream bitrate", mbps(e.indicatedBitrate)) }
        }
        if let pi, let r = pi.loadedTimeRanges.map({ $0.timeRangeValue }).first(where: { $0.containsTime(player.currentTime()) }) {
            add("Buffer ahead", String(format: "%.1f s", max(r.end.seconds - now, 0)))
        }
        if let e = log {
            add("Dropped frames", "\(max(e.numberOfDroppedVideoFrames, 0))")
            add("Stalls", "\(max(e.numberOfStalls, 0))")
        }
        add("Session", String(session.prefix(8)))
        section("Network")

        stats = sections
        statsPulse.toggle()
    }

    private func tick(_ secs: Double) {
        let status = player.timeControlStatus
        let playing = status != .paused
        if playing != isPlaying { isPlaying = playing }
        let buffering = status == .waitingToPlayAtSpecifiedRate
        if buffering != isBuffering { isBuffering = buffering }
        guard secs.isFinite, secs >= 0 else { return }
        if isLive {
            if Date().timeIntervalSince(lastReport) > 10, let path = liveSessionPath, let api {
                lastReport = Date()
                let s = session, state = isPlaying ? "playing" : "paused", ms = Int(secs * 1000)
                Task { await api.liveTimeline(sessionPath: path, session: s, state: state, timeMs: ms) }
            }
            return
        }
        if !isScrubbing { scrubTime = secs }

        if let intro {
            let show = secs >= intro.start && secs < intro.end - 1
            if show != showSkipIntro { showSkipIntro = show }
        }
        let nearEnd = credits.map { secs >= $0 } ?? (duration > 60 && secs > duration - 30)
        let nextUp = nearEnd && nextEpisode != nil
        if nextUp != showNextUp { showNextUp = nextUp }

        if Date().timeIntervalSince(lastReport) > 10 {
            lastReport = Date()
            report(isPlaying ? "playing" : "paused")
        }
    }

    // MARK: Controls

    func togglePlay() {
        if player.timeControlStatus == .paused { player.play() } else { player.pause() }
        isPlaying = player.timeControlStatus != .paused
        report(isPlaying ? "playing" : "paused")
        poke()
    }

    func seek(by delta: Double) {
        let upper = duration > 0 ? duration : .greatestFiniteMagnitude
        let t = min(max(scrubTime + delta, 0), upper)
        scrubTime = t
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600))
        flash(delta < 0 ? -1 : 1)
        poke()
    }

    func scrubbing(_ editing: Bool) {
        isScrubbing = editing
        if !editing {
            player.seek(to: CMTime(seconds: scrubTime, preferredTimescale: 600),
                        toleranceBefore: .zero, toleranceAfter: .zero)
        }
        poke()
    }

    func skipIntro() {
        guard let intro else { return }
        scrubTime = intro.end
        player.seek(to: CMTime(seconds: intro.end, preferredTimescale: 600))
        showSkipIntro = false
    }

    func toggleControls() {
        if controlsVisible { hideControls() } else { poke() }
    }

    func hideControls() {
        hideTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { controlsVisible = false }
    }

    func open(_ p: Panel) {
        panel = p
        poke()
    }

    func closePanel() {
        panel = .none
        poke()
    }

    /// Shows the controls and restarts the 4-second auto-hide timer.
    func poke() {
        if !controlsVisible { withAnimation(.easeOut(duration: 0.2)) { controlsVisible = true } }
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, !Task.isCancelled else { return }
            if self.isPlaying && !self.isScrubbing && self.panel == .none {
                withAnimation(.easeOut(duration: 0.3)) { self.controlsVisible = false }
            }
        }
    }

    private func flash(_ dir: Int) {
        seekFlash = dir
        flashTask?.cancel()
        flashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard let self, !Task.isCancelled else { return }
            self.seekFlash = 0
        }
    }

    // MARK: Tracks, quality, episodes

    func selectAudio(_ id: Int) async {
        await changeStreams(audio: id, subtitle: nil)
    }

    func selectSubtitle(_ id: Int) async {
        await changeStreams(audio: nil, subtitle: id)
    }

    private func changeStreams(audio: Int?, subtitle: Int?) async {
        guard let api, let item, let partID = item.Media?.first?.Part?.first?.id, localFile == nil else { return }
        let at = scrubTime
        do {
            try await api.setStreams(partID: partID, audio: audio, subtitle: subtitle)
            if let m = try? await api.metadata(item.ratingKey, markers: true) { self.item = m }
            // A different audio track needs the server to remux; subtitles get burned in.
            forceTranscode = audio != nil || forceTranscode
            endSession()
            startStream(at: at)
        } catch {
            self.error = error.localizedDescription
        }
        closePanel()
    }

    func setQuality(_ q: Quality) {
        guard q != quality, localFile == nil else { closePanel(); return }
        quality = q
        let at = scrubTime
        endSession()
        startStream(at: at)
        closePanel()
    }

    func play(_ ep: PlexItem) async {
        closePanel()
        localFile = DownloadManager.shared.localURL(for: ep.ratingKey)
        forceTranscode = false
        await load(ep, resumeAt: nil)
    }

    func playNext() async {
        guard let next = nextEpisode else { return }
        await play(next)
    }

    private func didReachEnd() {
        if isLive {
            finished = true
        } else if nextEpisode != nil {
            Task { await playNext() }
        } else {
            finished = true
        }
    }

    // MARK: Reporting

    private func report(_ state: String) {
        guard let api, let item else { return }
        let secs = player.currentTime().seconds
        guard secs.isFinite, secs > 0 else { return }
        let ms = Int(secs * 1000)
        let total = Int(duration * 1000)
        let key = item.ratingKey
        Task { try? await api.timeline(ratingKey: key, state: state, timeMs: ms, durationMs: total) }
    }

    /// Reports the end of the current item and frees the server's transcoder.
    private func endSession() {
        guard let item, player.currentItem != nil else { return }
        report("stopped")
        if let api {
            let secs = player.currentTime().seconds
            if duration > 0, secs.isFinite, secs / duration > 0.9 {
                let key = item.ratingKey
                Task { try? await api.setWatched(key, true) }
            }
            if isTranscode {
                let s = session
                Task { try? await api.stopTranscode(session: s) }
            }
        }
        player.pause()
    }

    // MARK: Mini player, brightness, volume, orientation

    func togglePiP() {
        guard let pip else { return }
        if pip.isPictureInPictureActive { pip.stopPictureInPicture() } else { pip.startPictureInPicture() }
    }

    fileprivate func pipDidStart() {
        pipActive = true
        onPiPStarted?()
    }

    fileprivate func pipRestore() {
        onPiPRestore?()
    }

    fileprivate func pipDidStop() {
        pipActive = false
        onPiPStopped?()
    }

    /// Called when the full-screen player appears: remembers the phone's brightness so it can be put back.
    func screenAppeared() {
        if savedBrightness == nil { savedBrightness = UIScreen.main.brightness }
        brightness = Double(UIScreen.main.brightness)
        volume = Double(AVAudioSession.sharedInstance().outputVolume)
        applyOrientation()
    }

    func screenDisappeared() {
        if let b = savedBrightness { UIScreen.main.brightness = b }
        savedBrightness = nil
    }

    func setBrightness(_ v: Double) {
        brightness = min(max(v, 0), 1)
        UIScreen.main.brightness = CGFloat(brightness)
        poke()
    }

    func setVolume(_ v: Double) {
        volume = min(max(v, 0), 1)
        volumeSlider?.value = Float(volume)
        poke()
    }

    func togglePortrait() {
        portrait.toggle()
        applyOrientation()
        poke()
    }

    func applyOrientation() {
        if portrait {
            Orientation.lock(.portrait, rotateTo: .portrait)
        } else {
            Orientation.lock(.landscape, rotateTo: .landscapeRight)
        }
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        screenDisappeared()
        endSession()
        if let path = liveSessionPath, let api {
            let s = session
            liveSessionPath = nil
            Task { await api.endLive(sessionPath: path, session: s) }
        }
        hideTask?.cancel()
        statsTask?.cancel()
        if let o = timeObserver { player.removeTimeObserver(o) }
        timeObserver = nil
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        statusObservation = nil
        volumeObservation = nil
        player.replaceCurrentItem(with: nil)
    }
}

struct StatLine: Identifiable, Equatable {
    let label: String
    let value: String
    var id: String { label }
}

struct StatSection: Identifiable, Equatable {
    let title: String
    let rows: [StatLine]
    var id: String { title }
}

/// Bridges the system picture-in-picture callbacks to the model.
final class PiPDelegate: NSObject, AVPictureInPictureControllerDelegate {
    weak var model: PlayerModel?

    func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        Task { @MainActor [weak self] in self?.model?.pipDidStart() }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        Task { @MainActor [weak self] in self?.model?.pipDidStop() }
    }

    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        Task { @MainActor [weak self] in self?.model?.pipDidStop() }
    }

    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        Task { @MainActor [weak self] in
            self?.model?.pipRestore()
            completionHandler(true)
        }
    }
}

/// A hidden system volume view: moving its slider changes the phone's volume and hides the volume pop-up.
struct SystemVolumeBridge: UIViewRepresentable {
    let model: PlayerModel

    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: CGRect(x: -200, y: -200, width: 10, height: 10))
        v.alpha = 0.01
        return v
    }

    func updateUIView(_ v: MPVolumeView, context: Context) {
        if model.volumeSlider == nil {
            model.volumeSlider = v.subviews.compactMap { $0 as? UISlider }.first
        }
    }
}

/// Netflix-style vertical level for brightness and volume: drag up or down anywhere on it.
struct VerticalLevel: View {
    let value: Double
    let icon: String
    let label: String
    let onChange: (Double) -> Void
    private let height: CGFloat = 150

    var body: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .bottom) {
                Capsule().fill(Color.white.opacity(0.25)).frame(width: 5, height: height)
                Capsule().fill(Color.white).frame(width: 5, height: max(CGFloat(value) * height, 5))
            }
            .frame(width: 44, height: height)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                onChange(Double(1 - g.location.y / height))
            })
            Image(systemName: icon).font(.system(size: 16, weight: .semibold))
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(value * 100)) percent")
        .accessibilityAdjustableAction { dir in
            onChange(value + (dir == .increment ? 0.1 : -0.1))
        }
    }
}

// MARK: - Video surface

final class PlayerSurface: UIView {
    var hosted: AVPlayerLayer? {
        didSet {
            guard oldValue !== hosted else { return }
            oldValue?.removeFromSuperlayer()
            if let h = hosted { layer.addSublayer(h) }
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hosted?.frame = bounds
        CATransaction.commit()
    }
}

struct PlayerLayerView: UIViewRepresentable {
    let playerLayer: AVPlayerLayer

    func makeUIView(context: Context) -> PlayerSurface {
        let v = PlayerSurface()
        v.backgroundColor = .black
        v.hosted = playerLayer
        return v
    }

    func updateUIView(_ uiView: PlayerSurface, context: Context) {
        uiView.hosted = playerLayer
    }
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(red: 0.90, green: 0.04, blue: 0.08, alpha: 1)
        v.prioritizesVideoDevices = true
        return v
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

func timeString(_ s: Double) -> String {
    guard s.isFinite, s > 0 else { return "0:00" }
    let t = Int(s)
    let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

// MARK: - Screen

struct PlayerScreen: View {
    let request: PlayRequest
    @EnvironmentObject var app: AppState
    @ObservedObject var model: PlayerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            SystemVolumeBridge(model: model).frame(width: 1, height: 1)
            PlayerLayerView(playerLayer: model.playerLayer).ignoresSafeArea()

            // Tap to show/hide, double-tap a side to skip 10 s.
            HStack(spacing: 0) {
                tapZone(-10)
                tapZone(10)
            }
            .ignoresSafeArea()

            seekFlashes

            if model.isBuffering && model.error == nil {
                ProgressView().scaleEffect(1.6).tint(.white)
            }

            if model.controlsVisible && model.panel == .none {
                controls.transition(.opacity)
            }

            actionButtons

            if model.showStats && model.panel == .none {
                statsOverlay
            }

            if model.panel != .none {
                panelView.transition(.move(edge: .trailing))
            }

            if let e = model.error {
                errorView(e)
            }
        }
        .foregroundColor(.white)
        .statusBar(hidden: true)
        .task { await model.start(request, api: app.api) }
        .onAppear {
            model.screenAppeared()
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model.screenDisappeared()
            Orientation.lock(.portrait, rotateTo: .portrait)
            // Leaving for the mini player keeps playback going; anything else ends it.
            if !model.pipActive {
                model.stop()
                app.playerClosed(model)
            }
        }
        .onChange(of: model.finished) { done in
            if done { close() }
        }
        .animation(.easeOut(duration: 0.2), value: model.panel)
    }

    private func close() {
        model.stop()
        app.playerClosed(model)
        dismiss()
    }

    /// Plex-style playback info: a scrolling panel that always fits on screen and refreshes every second.
    private var statsOverlay: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Circle().fill(Color.green).frame(width: 7, height: 7).opacity(model.statsPulse ? 1 : 0.35)
                    Text("Playback info").font(.footnote.weight(.bold))
                    Text("live · every second").font(.caption2).foregroundColor(Color(white: 0.64))
                    Spacer()
                    Button { model.toggleStats() } label: {
                        Image(systemName: "xmark").font(.caption.weight(.bold)).frame(width: 32, height: 32)
                    }
                    .accessibilityLabel("Hide playback info")
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(model.stats) { sec in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(sec.title.uppercased())
                                    .font(.system(size: 10, weight: .bold))
                                    .kerning(1)
                                    .foregroundColor(Color(red: 1, green: 0.42, blue: 0.42))
                                ForEach(sec.rows) { line in
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(line.label)
                                            .foregroundColor(Color(white: 0.65))
                                            .frame(width: 96, alignment: .leading)
                                        Text(line.value)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .font(.system(size: 11, design: .monospaced))
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
            }
            .frame(width: min(340, geo.size.width - 24))
            .frame(maxHeight: max(geo.size.height - 76, 120), alignment: .top)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.05).opacity(0.94)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.12), lineWidth: 1))
            .padding(.leading, 12)
            .padding(.top, 64)
            .animation(.easeInOut(duration: 0.4), value: model.statsPulse)
        }
    }

    // MARK: Pieces

    private func tapZone(_ delta: Double) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                TapGesture(count: 2).onEnded { if !model.isLive { model.seek(by: delta) } }
                    .exclusively(before: TapGesture().onEnded { model.toggleControls() })
            )
    }

    private var seekFlashes: some View {
        HStack {
            flashBadge("gobackward.10").opacity(model.seekFlash == -1 ? 1 : 0)
            Spacer()
            flashBadge("goforward.10").opacity(model.seekFlash == 1 ? 1 : 0)
        }
        .padding(.horizontal, 80)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.15), value: model.seekFlash)
    }

    private func flashBadge(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 30, weight: .semibold))
            .frame(width: 80, height: 80)
            .background(Circle().fill(Color.black.opacity(0.5)))
    }

    private var controls: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { model.hideControls() }

            if !model.showStats {
            HStack {
                VerticalLevel(value: model.brightness, icon: "sun.max.fill", label: "Brightness") { model.setBrightness($0) }
                Spacer()
                VerticalLevel(value: model.volume, icon: "speaker.wave.2.fill", label: "Volume") { model.setVolume($0) }
            }
            .padding(.horizontal, 28)
            }

            VStack(spacing: 0) {
                topBar
                Spacer()
                centerButtons
                Spacer()
                if model.isLive {
                    liveBar
                } else {
                    scrubber
                    bottomBar
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { close() } label: {
                Image(systemName: "arrow.left").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close player")
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title).font(.headline).lineLimit(1)
                if let s = model.subtitle {
                    Text(s).font(.caption).foregroundColor(Color(white: 0.8)).lineLimit(1)
                }
            }
            Spacer()
            if model.isLive {
                Text("LIVE")
                    .font(.caption.weight(.heavy))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.red))
            } else if !model.badge.isEmpty {
                Text(model.badge)
                    .font(.caption.weight(.bold))
                    .foregroundColor(badgeTone(model.badge))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(badgeTone(model.badge), lineWidth: 1.5))
            }
            Button { model.toggleStats() } label: {
                Image(systemName: "info.circle").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Stats for nerds")
            Button { model.togglePortrait() } label: {
                Image(systemName: "rotate.right").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel(model.portrait ? "Watch in landscape" : "Watch in portrait")
            if model.pipSupported {
                Button { model.togglePiP() } label: {
                    Image(systemName: "pip.enter").font(.title3).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Mini player")
            }
            AirPlayButton().frame(width: 44, height: 44)
        }
    }

    /// Direct Play white, Direct Stream blue, Transcode amber: what the server is doing, at a glance.
    private func badgeTone(_ badge: String) -> Color {
        if badge.hasPrefix("Transcode") { return Color(red: 0.98, green: 0.75, blue: 0.14) }
        if badge == "Direct Stream" { return Color(red: 0.49, green: 0.83, blue: 0.99) }
        return .white
    }

    private var centerButtons: some View {
        HStack(spacing: 64) {
            if !model.isLive { backButton }
            Button { model.togglePlay() } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 36))
                    .frame(width: 76, height: 76)
                    .background(Circle().fill(Color.white.opacity(0.15)))
                    .overlay(Circle().stroke(Color.white.opacity(0.24), lineWidth: 1))
            }
            .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
            if !model.isLive { forwardButton }
        }
    }

    private var backButton: some View {
        Button { model.seek(by: -10) } label: {
                Image(systemName: "gobackward.10").font(.system(size: 30)).frame(width: 56, height: 56)
        }
        .accessibilityLabel("Back 10 seconds")
    }

    private var forwardButton: some View {
        Button { model.seek(by: 10) } label: {
            Image(systemName: "goforward.10").font(.system(size: 30)).frame(width: 56, height: 56)
        }
        .accessibilityLabel("Forward 10 seconds")
    }

    private var scrubber: some View {
        HStack(spacing: 12) {
            Text(timeString(model.scrubTime)).font(.caption.monospacedDigit())
            Slider(value: $model.scrubTime, in: 0...max(model.duration, 1),
                   onEditingChanged: { model.scrubbing($0) })
                .tint(.brand)
            Text("-" + timeString(max(model.duration - model.scrubTime, 0))).font(.caption.monospacedDigit())
        }
    }

    private var liveBar: some View {
        HStack(spacing: 12) {
            if let now = model.liveChannel?.now {
                ProgressBarView(fraction: now.progress(at: Date())).frame(maxWidth: 260)
            }
            Spacer()
            barButton("Channels", icon: "list.bullet.rectangle") { model.open(.channels) }
                .frame(maxWidth: 180)
        }
        .padding(.bottom, 4)
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            if !model.episodes.isEmpty {
                barButton("Episodes", icon: "rectangle.stack") { model.open(.episodes) }
            }
            barButton("Audio & Subtitles", icon: "text.bubble") { model.open(.audioSubs) }
            barButton("Quality", icon: "slider.horizontal.3") { model.open(.quality) }
            if model.nextEpisode != nil {
                barButton("Next Episode", icon: "forward.end.fill") { Task { await model.playNext() } }
            }
        }
    }

    /// Icon beside the label in landscape; icon above it in portrait, so all four fit across the phone.
    private func barButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if model.portrait {
                VStack(spacing: 5) {
                    Image(systemName: icon).font(.system(size: 18))
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: 56)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                    Text(title).font(.footnote.weight(.semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    /// Skip Intro / Next Episode stay visible even when the controls are hidden.
    private var actionButtons: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                if model.showSkipIntro {
                    pillButton("Skip Intro", icon: nil) { model.skipIntro() }
                } else if model.showNextUp, let next = model.nextEpisode {
                    pillButton("Next Episode · \(next.episodeLabel)", icon: "play.fill") {
                        Task { await model.playNext() }
                    }
                }
            }
        }
        .padding(.trailing, 28)
        .padding(.bottom, model.controlsVisible ? 110 : 36)
        .animation(.easeOut(duration: 0.2), value: model.controlsVisible)
    }

    private func pillButton(_ title: String, icon: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon) }
                Text(title).font(.subheadline.weight(.bold))
            }
            .foregroundColor(.black)
            .padding(.horizontal, 18)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white))
        }
    }

    // MARK: Side panel

    private var panelView: some View {
        HStack(spacing: 0) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { model.closePanel() }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(panelTitle).font(.headline)
                    Spacer()
                    Button { model.closePanel() } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Close")
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        switch model.panel {
                        case .audioSubs: audioSubsList
                        case .quality: qualityList
                        case .episodes: episodeList
                        case .channels: channelList
                        case .none: EmptyView()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .frame(width: 360)
            .background(Color(white: 0.1).ignoresSafeArea())
        }
    }

    private var panelTitle: String {
        switch model.panel {
        case .audioSubs: return "Audio & Subtitles"
        case .quality: return "Quality"
        case .episodes: return model.item.map { "Season \($0.parentIndex ?? 1)" } ?? "Episodes"
        case .channels: return "Channels"
        case .none: return ""
        }
    }

    @ViewBuilder
    private var audioSubsList: some View {
        if model.isLocal {
            Text("This is a downloaded file, so its tracks can't be changed.")
                .font(.footnote).foregroundColor(.secondary).padding(.vertical, 8)
        }
        sectionHeader("Audio")
        ForEach(model.audioStreams) { s in
            optionRow(s.label, selected: s.id == model.selectedAudio) {
                Task { await model.selectAudio(s.id) }
            }
        }
        sectionHeader("Subtitles")
        optionRow("Off", selected: model.selectedSubtitle == 0) {
            Task { await model.selectSubtitle(0) }
        }
        ForEach(model.subtitleStreams) { s in
            optionRow(s.label, selected: s.id == model.selectedSubtitle) {
                Task { await model.selectSubtitle(s.id) }
            }
        }
    }

    @ViewBuilder
    private var qualityList: some View {
        ForEach(PlayerModel.Quality.all) { q in
            optionRow(q.label, selected: q == model.quality) { model.setQuality(q) }
        }
        Text("Lower quality uses less data. Original plays the file as-is when the iPhone supports it.")
            .font(.caption).foregroundColor(.secondary).padding(.top, 8)
    }

    @ViewBuilder
    private var episodeList: some View {
        ForEach(model.seasonEpisodes) { ep in
            Button {
                Task { await model.play(ep) }
            } label: {
                HStack(spacing: 10) {
                    PlexImage(path: ep.thumb, width: 220, height: 124)
                        .frame(width: 110, height: 62)
                        .clipped()
                        .overlay(alignment: .bottom) {
                            if let f = ep.progressFraction { ProgressBarView(fraction: f) }
                        }
                        .cornerRadius(4)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ep.index ?? 0). \(ep.title)")
                            .font(.subheadline.weight(ep.ratingKey == model.item?.ratingKey ? .bold : .regular))
                            .foregroundColor(ep.ratingKey == model.item?.ratingKey ? .brand : .white)
                            .lineLimit(2)
                        Text(formatDuration(ep.duration)).font(.caption).foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
            }
        }
    }

    @ViewBuilder
    private var channelList: some View {
        ForEach(model.channels) { ch in
            Button {
                Task { await model.tune(ch) }
            } label: {
                HStack(spacing: 10) {
                    PlexImage(path: ch.thumb, width: 120, height: 76)
                        .frame(width: 56, height: 35)
                        .clipped()
                        .cornerRadius(3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ch.number.isEmpty ? ch.title : "\(ch.number)  \(ch.title)")
                            .font(.subheadline.weight(ch.id == model.liveChannel?.id ? .bold : .regular))
                            .foregroundColor(ch.id == model.liveChannel?.id ? .brand : .white)
                            .lineLimit(1)
                        if let now = ch.now {
                            Text(now.title).font(.caption).foregroundColor(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundColor(.secondary)
            .padding(.top, 12)
            .padding(.bottom, 4)
    }

    private func optionRow(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark").opacity(selected ? 1 : 0).foregroundColor(.brand)
                Text(title).font(.subheadline.weight(selected ? .semibold : .regular)).lineLimit(2)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .disabled(model.isLocal)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle").font(.largeTitle)
            Text(message).multilineTextAlignment(.center)
            Button("Close") { close() }.buttonStyle(.bordered)
        }
        .padding(32)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.black.opacity(0.8)))
    }
}
