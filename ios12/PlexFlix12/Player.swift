import UIKit
import AVKit
import AVFoundation
import MediaPlayer

/// The view the video is drawn in.
final class VideoView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct Quality {
    let label: String
    let kbps: Int?
    let resolution: String?

    static let all = [
        Quality(label: "Original", kbps: nil, resolution: nil),
        Quality(label: "1080p · 12 Mbps", kbps: 12000, resolution: "1920x1080"),
        Quality(label: "720p · 4 Mbps", kbps: 4000, resolution: "1280x720"),
        Quality(label: "480p · 1.5 Mbps", kbps: 1500, resolution: "854x480"),
    ]

    var short: String { label.components(separatedBy: " ").first ?? label }
}

func timeString(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let s = Int(seconds)
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

/// The episode list that slides over the right side of the video, with a picture for each episode.
final class EpisodePanel: UIView, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private let episodes: [PlexItem]
    private let playing: String?
    private var season: Int?
    let seasonButton = makeButton(nil, background: .card)
    var onPick: ((PlexItem) -> Void)?
    var onClose: (() -> Void)?

    var seasons: [Int] { Array(Set(episodes.compactMap { $0.parentIndex })).sorted() }
    private var visible: [PlexItem] { episodes.filter { $0.parentIndex == season } }

    init(episodes: [PlexItem], playing: PlexItem?) {
        self.episodes = episodes
        self.playing = playing?.ratingKey
        season = playing?.parentIndex
        super.init(frame: .zero)
        backgroundColor = UIColor(white: 0.06, alpha: 0.96)

        let close = iconButton(Icon.close, label: "Close episodes") { [weak self] in self?.onClose?() }
        seasonButton.size(nil, 40)
        let header = stack(.horizontal, 12, [seasonButton, UIView(), close], align: .center)
        header.isLayoutMarginsRelativeArrangement = true
        header.layoutMargins = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 8)
        table.backgroundColor = .clear
        table.separatorColor = UIColor(white: 0.2, alpha: 1)
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 130
        table.tableFooterView = UIView()
        table.dataSource = self
        table.delegate = self
        table.register(MediaRowCell.self, forCellReuseIdentifier: "row")
        fill(with: stack(.vertical, 0, [header, table]), safeArea: true)
        show(season: season)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    static func title(_ season: Int?) -> String { season == 0 ? "Specials" : "Season \(season ?? 1)" }

    func isShowing(_ s: Int) -> Bool { s == season }

    func show(season s: Int?) {
        season = s
        seasonButton.setTitle(Self.title(s) + (seasons.count > 1 ? "  ▾" : ""), for: .normal)
        seasonButton.isEnabled = seasons.count > 1
        table.reloadData()
        table.layoutIfNeeded()
        guard !visible.isEmpty else { return }
        let row = visible.firstIndex { $0.ratingKey == playing } ?? 0
        table.scrollToRow(at: IndexPath(row: row, section: 0), at: .top, animated: false)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { visible.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        guard let c = cell as? MediaRowCell else { return cell }
        let ep = visible[indexPath.row], on = ep.ratingKey == playing
        c.backgroundColor = on ? UIColor(white: 0.18, alpha: 1) : .clear
        c.art.show(ep.thumb, 260, 146)
        c.line.fraction = on ? nil : ep.progressFraction
        c.title.text = "\(ep.index ?? 0). \(ep.title)"
        c.subtitle.text = [on ? "Now playing" : "", formatDuration(ep.duration), !on && ep.isWatched ? "Watched" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        c.subtitle.textColor = on ? .brand : .dim
        c.summary.text = ep.summary
        c.summary.isHidden = (ep.summary ?? "").isEmpty
        c.button.isHidden = true
        return c
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let ep = visible[indexPath.row]
        if ep.ratingKey == playing { onClose?() } else { onPick?(ep) }
    }
}

/// The channel list that slides over the right side of live TV, with what's on now.
final class ChannelPanel: UIView, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private var channels: [LiveChannel]
    private let playing: String?
    var onPick: ((LiveChannel) -> Void)?
    var onClose: (() -> Void)?

    init(channels: [LiveChannel], playing: LiveChannel?) {
        self.channels = channels
        self.playing = playing?.id
        super.init(frame: .zero)
        backgroundColor = UIColor(white: 0.06, alpha: 0.96)
        let close = iconButton(Icon.close, label: "Close channels") { [weak self] in self?.onClose?() }
        let header = stack(.horizontal, 12, [makeLabel("Channels", 18, .bold), UIView(), close], align: .center)
        header.isLayoutMarginsRelativeArrangement = true
        header.layoutMargins = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 8)
        table.backgroundColor = .clear
        table.separatorColor = UIColor(white: 0.2, alpha: 1)
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 86
        table.tableFooterView = UIView()
        table.dataSource = self
        table.delegate = self
        table.register(MediaRowCell.self, forCellReuseIdentifier: "row")
        fill(with: stack(.vertical, 0, [header, table]), safeArea: true)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func update(_ c: [LiveChannel]) {
        channels = c
        table.reloadData()
    }

    func scrollToPlaying() {
        table.reloadData()
        table.layoutIfNeeded()
        guard let row = channels.firstIndex(where: { $0.id == playing }) else { return }
        table.scrollToRow(at: IndexPath(row: row, section: 0), at: .top, animated: false)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { channels.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        guard let c = cell as? MediaRowCell else { return cell }
        let ch = channels[indexPath.row], on = ch.id == playing, show = ch.airing(at: Date())
        c.backgroundColor = on ? UIColor(white: 0.18, alpha: 1) : .clear
        c.art.show(ch.thumb, 240, 136)
        c.line.fraction = show?.progress(at: Date())
        c.title.text = ch.name
        c.subtitle.text = [on ? "Watching" : nil, show.map { "\($0.title) · \($0.timeRange)" }].compactMap { $0 }.joined(separator: "\n")
        c.subtitle.textColor = on ? .brand : .dim
        c.summary.isHidden = true
        let server = App.shared.server?.machineID
        c.showStar(Favourites.ids(server).contains(ch.id)) { [weak self] in
            Favourites.toggle(ch.id, server)
            self?.table.reloadData()
        }
        return c
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let ch = channels[indexPath.row]
        if ch.id == playing { onClose?() } else { onPick?(ch) }
    }
}

/// The picture above the timeline while dragging along it.
final class ScrubPreview: UIView {
    private let picture = UIImageView(frame: .zero)
    private let time = makeLabel(nil, 14, .bold)
    private let cache = NSCache<NSNumber, UIImage>()
    private var wanted = -1
    private var loading = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        isUserInteractionEnabled = false
        cache.countLimit = 60
        picture.contentMode = .scaleAspectFit
        picture.backgroundColor = .black
        picture.layer.cornerRadius = 6
        picture.clipsToBounds = true
        picture.layer.borderWidth = 1
        picture.layer.borderColor = UIColor(white: 1, alpha: 0.5).cgColor
        time.textAlignment = .center
        addSubview(picture)
        addSubview(time)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 24)
        time.frame = CGRect(x: 0, y: bounds.height - 22, width: bounds.width, height: 22)
    }

    /// `url` gives the picture for a time in milliseconds.
    func show(_ seconds: Double, url: @escaping (Int) -> URL?) {
        time.text = timeString(seconds)
        wanted = Int(seconds / 5) * 5000   // pictures are a few seconds apart anyway
        if let hit = cache.object(forKey: NSNumber(value: wanted)) { picture.image = hit }
        load(url)
    }

    func reset() {
        isHidden = true
        picture.image = nil
        cache.removeAllObjects()
        wanted = -1
    }

    /// One request at a time, always for the newest position, so fast dragging doesn't queue up old pictures.
    private func load(_ url: @escaping (Int) -> URL?) {
        let ms = wanted
        guard !loading, ms >= 0, cache.object(forKey: NSNumber(value: ms)) == nil, let u = url(ms) else { return }
        loading = true
        URLSession.shared.dataTask(with: u) { [weak self] data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let image = ok ? data.flatMap { UIImage(data: $0) } : nil
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.loading = false
                guard self.wanted >= 0 else { return }
                if let image = image {
                    self.cache.setObject(image, forKey: NSNumber(value: ms))
                    self.picture.image = image
                }
                if self.wanted != ms { self.load(url) }
            }
        }.resume()
    }
}

/// "Next episode" with its picture and title, shown near the end of an episode.
final class NextCard: TapButton {
    private let art = ArtView(corner: 5)
    private let name = makeLabel(nil, 15, .semibold, lines: 2)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0.12, alpha: 0.95)
        layer.cornerRadius = 10
        art.size(128, 72)
        let row = stack(.horizontal, 12, [art, stack(.vertical, 3, [makeLabel("Next episode", 12, .bold, .dim), name])], align: .center)
        row.isUserInteractionEnabled = false
        fill(with: row, inset: UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 14))
        size(310, nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ ep: PlexItem) {
        art.show(ep.thumb, 260, 146)
        name.text = "\(ep.index ?? 0). \(ep.title)"
        accessibilityLabel = "Next episode, \(ep.title)"
    }
}

/// Covers the whole player while it is locked, so touches reach nothing underneath. Holding the button unlocks it.
final class LockView: UIView {
    /// The round button, with a ring that fills while it is held.
    private final class HoldButton: UIView {
        private let ring = CAShapeLayer()
        private var timer: Timer?
        var onHold: ((Bool) -> Void)?
        var onDone: (() -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            let circle = UIView()
            circle.backgroundColor = UIColor(white: 0, alpha: 0.6)
            circle.layer.cornerRadius = 32
            circle.size(64, 64)
            let icon = UIImageView(image: Icon.lock)
            icon.tintColor = .white
            circle.center(icon)
            let track = CAShapeLayer()
            let path = UIBezierPath(arcCenter: CGPoint(x: 32, y: 32), radius: 30, startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true)
            for (l, alpha) in [(track, CGFloat(0.25)), (ring, CGFloat(1))] {
                l.path = path.cgPath
                l.fillColor = UIColor.clear.cgColor
                l.strokeColor = UIColor(white: 1, alpha: alpha).cgColor
                l.lineWidth = 4
                circle.layer.addSublayer(l)
            }
            ring.strokeEnd = 0
            let label = makeLabel("Hold to unlock", 13, .semibold)
            label.textAlignment = .center
            label.backgroundColor = UIColor(white: 0, alpha: 0.6)
            label.layer.cornerRadius = 6
            label.clipsToBounds = true
            label.size(124, 26)
            let s = stack(.vertical, 8, [circle, label], align: .center)
            s.isUserInteractionEnabled = false
            fill(with: s, inset: UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12))
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            onHold?(true)
            fillRing(to: 1, in: 0.8)
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
                self?.fillRing(to: 0, in: 0)
                self?.onDone?()
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let t = touches.first, !bounds.insetBy(dx: -20, dy: -20).contains(t.location(in: self)) { letGo() }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { letGo() }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { letGo() }

        private func letGo() {
            guard let t = timer, t.isValid else { return }
            t.invalidate()
            fillRing(to: 0, in: 0.15)
            onHold?(false)
        }

        private func fillRing(to end: CGFloat, in seconds: Double) {
            CATransaction.begin()
            if seconds > 0 { CATransaction.setAnimationDuration(seconds) } else { CATransaction.setDisableActions(true) }
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
            ring.strokeEnd = end
            CATransaction.commit()
        }
    }

    private let button = HoldButton(frame: .zero)
    private var timer: Timer?
    var onUnlock: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: centerXAnchor),
            button.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -24),
        ])
        button.onHold = { [weak self] down in self?.showButton(holding: down) }
        button.onDone = { [weak self] in self?.onUnlock?() }
        isAccessibilityElement = true
        accessibilityLabel = "Screen locked"
        accessibilityHint = "Unlocks the player"
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func accessibilityActivate() -> Bool {
        onUnlock?()
        return true
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { showButton() }

    /// Shows the unlock button, and hides it again after 3 seconds unless a finger is holding it.
    func showButton(holding: Bool = false) {
        timer?.invalidate()
        UIView.animate(withDuration: 0.2) { self.button.alpha = 1 }
        guard !holding else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            UIView.animate(withDuration: 0.3) { self?.button.alpha = 0 }
        }
    }
}

final class PlayerViewController: UIViewController, AVPictureInPictureControllerDelegate {
    /// Whether dragging up and down the video changes brightness and volume (More › Player).
    static var levelSwipes: Bool {
        get { UserDefaults.standard.object(forKey: "levelSwipes") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "levelSwipes") }
    }

    /// The player on screen or in the mini player.
    private(set) static var current: PlayerViewController?

    // What is playing
    private let request: PlayRequest
    private let api = App.shared.api
    private var item: PlexItem?
    private var localFile: URL?
    private var channel: LiveChannel?
    private var channels: [LiveChannel]
    private var flickTimer: Timer?
    private var tuned: LiveChannel?         // the channel on now, and the one before it
    private var lastChannel: LiveChannel?
    private let preview = ScrubPreview(frame: CGRect(x: 0, y: 0, width: 224, height: 150))
    private var episodes: [PlexItem] = []
    private var quality = Quality.all[0]
    private var session = UUID().uuidString
    private var isTranscode = false
    private var forceTranscode = false
    private var forceVideo = false
    private var livePath: String?
    private var liveDirectKey: String?
    private var intro: (start: Double, end: Double)?
    private var credits: Double?
    private var duration: Double = 0
    private var position: Double = 0
    private var loadID = 0
    private var lastReport = Date.distantPast
    private var serverInfo: [String: String] = [:]
    private var scrubbing = false
    private var starting = false          // opening a stream, up to its first jump to the resume point
    private var startPaused = false
    private var seekID = 0
    private var seekTarget: Double?       // where a jump is heading, until it is known to have worked
    private var closed = false

    // Player
    private let player = AVPlayer()
    private let video = VideoView()
    private var pip: AVPictureInPictureController?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var stateObservation: NSKeyValueObservation?
    private let itemObservers = Observers()
    private var hideTimer: Timer?
    private var statsTimer: Timer?
    private var hudTimer: Timer?
    private let startBrightness = UIScreen.main.brightness

    // Controls
    private let controls = UIView()
    private let lockView = LockView(frame: .zero)
    private var locked = false
    private var levelDrag = false         // this drag has gone far enough to change brightness or volume
    private let titleLabel = makeLabel(nil, 17, .bold)
    private let subtitleLabel = makeLabel(nil, 13, .regular, UIColor(white: 0.8, alpha: 1))
    private let badge = makeLabel(nil, 12, .semibold, UIColor(white: 0.8, alpha: 1))
    private let playButton = iconButton(Icon.bigPause, label: "Pause")
    private let slider = ScrubSlider(frame: .zero)
    private let nowLabel = makeLabel("0:00", 13)
    private let endLabel = makeLabel("0:00", 13)
    private let tracksButton = makeButton("Audio & Subtitles", background: .clear)
    private let qualityButton = makeButton("Quality", background: .clear)
    private let listButton = makeButton("Episodes", background: .clear)
    private let nextButton = makeButton("Next episode", background: .clear)
    private let skipButton = makeButton("Skip intro", background: UIColor(white: 0.15, alpha: 0.9))
    private let nextCard = NextCard(frame: .zero)
    private var panel: UIView?
    private var panelBackdrop: UIView?
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private let errorView = StatusView()
    private let hud = makeLabel(nil, 16, .semibold)
    private let stats = makeLabel(nil, 11, .regular, .white, lines: 0)
    private let volumeView = MPVolumeView(frame: CGRect(x: -500, y: -500, width: 100, height: 40))
    private var timeRow = UIStackView()

    private var isLive: Bool { channel != nil }

    init(request: PlayRequest) {
        self.request = request
        channels = request.channels
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .landscapeRight }

    // MARK: Screen

    override func viewDidLoad() {
        super.viewDidLoad()
        Self.current = self
        view.backgroundColor = .black
        video.playerLayer.player = player
        video.playerLayer.videoGravity = UserDefaults.standard.bool(forKey: "zoomToFill") ? .resizeAspectFill : .resizeAspect
        view.fill(with: video)
        view.addSubview(volumeView)
        buildControls()

        if AVPictureInPictureController.isPictureInPictureSupported() {
            pip = AVPictureInPictureController(playerLayer: video.playerLayer)
            pip?.delegate = self
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            self?.tick(t.seconds)
        }
        stateObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.stateChanged() }
        }
        start()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        poke()
    }

    private func buildControls() {
        let tap = TapGesture { [weak self] _ in self?.toggleControls() }
        let double = TapGesture(taps: 2) { [weak self] g in
            guard let self = self, !self.isLive else { return }
            self.seek(by: g.location(in: self.view).x < self.view.bounds.midX ? -10 : 10)
        }
        tap.require(toFail: double)
        let drag = PanGesture { [weak self] g in self?.dragged(g) }
        drag.maximumNumberOfTouches = 1   // two fingers are for zooming
        let pinch = PinchGesture { [weak self] g in self?.pinched(g) }
        [tap, double, drag, pinch].forEach { video.addGestureRecognizer($0) }
        // While the controls show they cover the video, so they get the same tap and drag.
        let controls = self.controls
        controls.backgroundColor = UIColor(white: 0, alpha: 0.45)
        controls.isUserInteractionEnabled = true
        controls.addGestureRecognizer(TapGesture { [weak self] _ in self?.toggleControls() })
        let controlsDrag = PanGesture { [weak self] g in self?.dragged(g) }
        controlsDrag.maximumNumberOfTouches = 1
        controls.addGestureRecognizer(controlsDrag)
        controls.addGestureRecognizer(PinchGesture { [weak self] g in self?.pinched(g) })
        view.fill(with: controls)

        let close = iconButton(Icon.close, label: "Close player") { [weak self] in self?.close() }
        let rotate = iconButton(Icon.rotate, label: "Rotate") { [weak self] in self?.rotate() }
        let lock = iconButton(Icon.lock, label: "Lock the screen") { [weak self] in self?.lock() }
        let info = iconButton(Icon.info, label: "Playback info") { [weak self] in self?.toggleStats() }
        let mini = iconButton(Icon.miniPlayer, label: "Mini player") { [weak self] in self?.pip?.startPictureInPicture() }
        mini.isHidden = !AVPictureInPictureController.isPictureInPictureSupported()
        let airPlay = AVRoutePickerView(frame: .zero)
        airPlay.tintColor = .white
        airPlay.activeTintColor = .brand
        airPlay.size(44, 44)
        badge.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let top = stack(.horizontal, 4, [close, stack(.vertical, 1, [titleLabel, subtitleLabel, badge]), lock, info, rotate, mini, airPlay], align: .center)

        let back = makeButton("−10", background: .clear) { [weak self] in self?.seek(by: -10) }
        let forward = makeButton("+10", background: .clear) { [weak self] in self?.seek(by: 10) }
        back.accessibilityLabel = "Back 10 seconds"
        forward.accessibilityLabel = "Forward 10 seconds"
        for b in [back, forward] {
            b.titleLabel?.font = .systemFont(ofSize: 22, weight: .bold)
            b.size(76, 60)
        }
        if request.live != nil {
            // Live TV can't skip, so these change the channel instead.
            for (b, title, label, step) in [(back, "CH −", "Previous channel", -1), (forward, "CH +", "Next channel", 1)] {
                b.setTitle(title, for: .normal)
                b.accessibilityLabel = label
                b.onTap = { [weak self] in self?.flick(by: step) }
                b.isHidden = channels.count < 2
            }
        }
        playButton.onTap = { [weak self] in self?.togglePlay() }
        let middle = stack(.horizontal, 28, [back, playButton, forward], align: .center)

        for l in [nowLabel, endLabel] { l.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular) }
        slider.minimumTrackTintColor = .brand
        slider.accessibilityLabel = "Position"
        slider.onScrub = { [weak self] value, dragging in
            guard let self = self else { return }
            self.scrubbing = dragging
            self.nowLabel.text = timeString(Double(value))
            self.showPreview(dragging ? Double(value) : nil)
            if !dragging { self.jump(to: Double(value)) }
            self.poke()
        }
        timeRow = stack(.horizontal, 10, [nowLabel, slider, endLabel], align: .center)
        tracksButton.onTap = { [weak self] in self?.showTracks() }
        qualityButton.onTap = { [weak self] in self?.showQuality() }
        listButton.onTap = { [weak self] in self?.showList() }
        nextButton.onTap = { [weak self] in
            guard let self = self else { return }
            guard self.isLive else { return self.playNext() }
            if let last = self.lastChannel {
                self.tune(last)
                self.poke()
            }
        }
        let buttons = stack(.horizontal, 4, [tracksButton, qualityButton, listButton, nextButton], distribute: .fillProportionally)
        for b in [tracksButton, qualityButton, listButton, nextButton] {
            b.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            b.contentEdgeInsets = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
            b.size(nil, 44)
        }
        let bottom = stack(.vertical, 4, [timeRow, buttons])

        for v in [top, middle, bottom] {
            v.translatesAutoresizingMaskIntoConstraints = false
            controls.addSubview(v)
        }
        let g = controls.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            top.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 8),
            top.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -8),
            middle.centerXAnchor.constraint(equalTo: controls.centerXAnchor),
            middle.centerYAnchor.constraint(equalTo: controls.centerYAnchor),
            bottom.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 16),
            bottom.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -16),
            bottom.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -8),
        ])

        controls.addSubview(preview)
        spinner.isUserInteractionEnabled = false
        view.center(spinner)

        skipButton.size(nil, 44)
        skipButton.isHidden = true
        view.addSubview(skipButton)
        nextCard.isHidden = true
        nextCard.onTap = { [weak self] in self?.playNext() }
        view.addSubview(nextCard)
        hud.isHidden = true
        hud.textAlignment = .center
        hud.backgroundColor = UIColor(white: 0, alpha: 0.7)
        hud.layer.cornerRadius = 8
        hud.clipsToBounds = true
        hud.size(170, 40)
        view.addSubview(hud)
        stats.isHidden = true
        stats.backgroundColor = UIColor(white: 0, alpha: 0.7)
        stats.isUserInteractionEnabled = false
        stats.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stats)
        let vg = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            skipButton.trailingAnchor.constraint(equalTo: vg.trailingAnchor, constant: -20),
            skipButton.bottomAnchor.constraint(equalTo: vg.bottomAnchor, constant: -104),
            nextCard.trailingAnchor.constraint(equalTo: vg.trailingAnchor, constant: -20),
            nextCard.bottomAnchor.constraint(equalTo: vg.bottomAnchor, constant: -104),
            hud.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hud.topAnchor.constraint(equalTo: vg.topAnchor, constant: 64),
            stats.leadingAnchor.constraint(equalTo: vg.leadingAnchor, constant: 16),
            stats.topAnchor.constraint(equalTo: vg.topAnchor, constant: 72),
        ])
        lockView.isHidden = true
        lockView.onUnlock = { [weak self] in self?.unlock() }
        view.fill(with: lockView)
    }

    // MARK: Loading

    private func start() {
        if let ch = request.live {
            tune(ch)
        } else if let it = request.item {
            localFile = request.localFile
            load(it, resumeAt: request.fromStart ? 0 : nil)
        }
    }

    private func load(_ base: PlexItem, resumeAt: Double?) {
        endSession()
        closePanel()
        preview.reset()
        nextCard.isHidden = true
        loadID += 1
        let id = loadID
        clearError()
        spinner.startAnimating()
        intro = nil
        credits = nil
        skipButton.isHidden = true
        item = base
        duration = Double(base.duration ?? 0) / 1000
        updateText()

        guard localFile == nil, let api = api else { return begin(base, resumeAt: resumeAt) }
        api.metadata(base.ratingKey, markers: true) { [weak self] result in
            guard let self = self, id == self.loadID, !self.closed else { return }
            self.begin(result.value ?? base, resumeAt: resumeAt)
        }
    }

    private func begin(_ full: PlexItem, resumeAt: Double?) {
        item = full
        duration = Double(full.duration ?? 0) / 1000
        for m in full.Marker ?? [] {
            guard let s = m.startTimeOffset else { continue }
            if m.type == "intro", let e = m.endTimeOffset { intro = (Double(s) / 1000, Double(e) / 1000) }
            if m.type == "credits", credits == nil { credits = Double(s) / 1000 }
        }
        if full.type == "episode", let show = full.grandparentRatingKey, episodes.first?.grandparentRatingKey != show {
            api?.allLeaves(show) { [weak self] result in
                self?.episodes = result.value ?? []
                self?.updateText()
            }
        }
        var at = resumeAt ?? Double(full.viewOffset ?? 0) / 1000
        if duration > 0 && at > duration * 0.95 { at = 0 }
        startStream(at: at)
    }

    private func startStream(at: Double, paused: Bool = false) {
        guard let item = item else { return }
        clearError()
        startPaused = paused
        session = UUID().uuidString
        serverInfo = [:]
        if let local = localFile {
            isTranscode = false
            badge.text = "Downloaded"
            play(local, at: at)
        } else if let api = api, let s = api.streamURL(for: item, session: session, forceTranscode: forceTranscode, forceVideo: forceVideo,
                                                       maxKbps: quality.kbps, resolution: quality.resolution) {
            isTranscode = s.transcode
            badge.text = !s.transcode ? "Direct Play" : (quality.kbps == nil ? "Streaming" : "Transcode · \(quality.short)")
            play(s.url, at: at)
            if s.transcode {
                // A few seconds in, ask the server what it actually decided.
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.askServer() }
            }
        } else {
            show(error: "This item can't be played.")
        }
        updateText()
    }

    private func askServer() {
        guard let api = api, !closed else { return }
        let s = session
        api.sessionInfo(session: s) { [weak self] info in
            guard let self = self, self.session == s else { return }
            self.serverInfo = info
            guard self.isTranscode, !self.isLive, let v = info["ts.videoDecision"] else { return }
            self.badge.text = v == "copy" ? "Direct Stream" : (self.quality.kbps == nil ? "Transcode" : "Transcode · \(self.quality.short)")
        }
    }

    private func play(_ url: URL, at: Double) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        let it = AVPlayerItem(url: url)
        statusObservation = it.observe(\.status, options: [.new]) { [weak self] it, _ in
            DispatchQueue.main.async { self?.statusChanged(it, at: at) }
        }
        itemObservers.removeAll()
        itemObservers.on(.AVPlayerItemDidPlayToEndTime, object: it) { [weak self] in self?.reachedEnd() }
        position = at
        starting = true
        seekID += 1        // forget any jump in the previous stream
        seekTarget = nil
        spinner.startAnimating()
        player.replaceCurrentItem(with: it)
    }

    private func statusChanged(_ it: AVPlayerItem, at: Double) {
        guard it === player.currentItem, !closed else { return }
        switch it.status {
        case .failed:
            if isLive, let key = liveDirectKey, let u = api?.url(key, [], token: true) {
                liveDirectKey = nil
                return play(u, at: 0)
            }
            // This device couldn't play it as it is: have the server convert everything, once.
            if !isLive, localFile == nil, !forceVideo {
                freeTranscoder()
                forceTranscode = true
                forceVideo = true
                return startStream(at: position, paused: startPaused)   // it may have failed after a jump, so not `at`
            }
            show(error: it.error?.localizedDescription ?? "Playback failed.")
        case .readyToPlay:
            let d = it.duration.seconds
            if d.isFinite, d > 0 { duration = d }
            guard starting else { return }   // only the first time: later on this would jump back to the start point
            if at > 3 {
                let id = seekID
                player.seek(to: CMTime(seconds: at, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                    DispatchQueue.main.async {
                        guard let self = self, !self.closed, it === self.player.currentItem else { return }
                        self.starting = false
                        if id == self.seekID { self.position = at }
                        self.begun()
                    }
                }
            } else {
                starting = false
                begun()
            }
            updateText()
            poke()
        default:
            break
        }
    }

    private func begun() {
        if startPaused { stateChanged() } else { player.play() }
        startPaused = false
    }

    // MARK: Live TV

    /// Moves up or down the channel list. The name changes at once; the tuner follows when the flicking stops.
    private func flick(by step: Int) {
        guard isLive, let next = Favourites.neighbour(of: channel?.id, in: channels,
                                                      favourites: Favourites.ids(App.shared.server?.machineID), step: step) else { return }
        loadID += 1        // a channel still being tuned is no longer wanted
        channel = next
        clearError()
        player.pause()
        player.replaceCurrentItem(with: nil)
        spinner.startAnimating()
        updateText()
        poke()
        flickTimer?.invalidate()
        flickTimer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: false) { [weak self] _ in self?.tune(next) }
    }

    private func tune(_ ch: LiveChannel, retry: Bool = true) {
        flickTimer?.invalidate()
        loadID += 1
        let id = loadID
        player.pause()
        player.replaceCurrentItem(with: nil)
        channel = ch
        if let t = tuned, t.id != ch.id { lastChannel = t }
        tuned = ch
        clearError()
        spinner.startAnimating()
        badge.text = "LIVE"
        updateText()
        guard let api = api else { return show(error: "Not connected to a server.") }

        // Free the tuner before asking for another channel, or a one-tuner server says it is busy.
        releaseTuner { [weak self] in
            guard let self = self, id == self.loadID, !self.closed else { return }
            let s = UUID().uuidString
            self.session = s
            api.tune(ch, session: s) { [weak self] result in
                switch result {
                case .success(let t):
                    guard let self = self, id == self.loadID, !self.closed else {
                        return api.endLive(sessionPath: t.sessionPath, session: s)   // closed while tuning
                    }
                    self.livePath = t.sessionPath
                    self.liveDirectKey = t.partKey
                    guard let u = api.liveStreamURL(sessionPath: t.sessionPath, session: s) else {
                        return self.show(error: "Plex couldn't tune that channel.")
                    }
                    self.isTranscode = true
                    self.play(u, at: 0)
                case .failure(let e):
                    guard let self = self, id == self.loadID, !self.closed else { return }
                    guard retry, case LiveError.busy = e else { return self.show(error: e.localizedDescription) }
                    // The server may still be letting go of the last channel.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                        guard let self = self, id == self.loadID, !self.closed else { return }
                        self.tune(ch, retry: false)
                    }
                }
            }
        }
    }

    private func releaseTuner(done: @escaping () -> Void = {}) {
        guard let path = livePath, let api = api else { return done() }
        livePath = nil
        api.endLive(sessionPath: path, session: session, done: done)
    }

    // MARK: Text and state

    private func updateText() {
        if let ch = channel {
            titleLabel.text = ch.name
            subtitleLabel.text = ch.airing(at: Date()).map { "\($0.title) · \($0.timeRange)" }
        } else if let it = item {
            titleLabel.text = it.displayTitle
            subtitleLabel.text = it.type == "episode" ? "\(it.episodeLabel) · \(it.title)" : it.year.map { String($0) }
        }
        timeRow.isHidden = isLive
        tracksButton.setTitle(isLive ? "Subtitles" : "Audio & Subtitles", for: .normal)
        tracksButton.isHidden = isLive ? captions == nil : localFile != nil || item == nil
        qualityButton.isHidden = isLive || localFile != nil
        qualityButton.setTitle("Quality: \(quality.short)", for: .normal)
        listButton.setTitle(isLive ? "Channels" : "Episodes", for: .normal)
        listButton.isHidden = isLive ? channels.count < 2 : episodes.isEmpty
        nextButton.setTitle(isLive ? "Last channel" : "Next episode", for: .normal)
        nextButton.isHidden = isLive ? lastChannel == nil : nextEpisode == nil
        slider.maximumValue = Float(max(duration, 1))
        endLabel.text = timeString(duration)
    }

    private var nextEpisode: PlexItem? {
        guard !isLive, let i = episodes.firstIndex(where: { $0.ratingKey == item?.ratingKey }), i + 1 < episodes.count else { return nil }
        return episodes[i + 1]
    }

    private func streams(_ type: Int) -> [PlexStream] {
        item?.Media?.first?.Part?.first?.Stream?.filter { $0.streamType == type } ?? []
    }

    private func stateChanged() {
        let playing = player.timeControlStatus != .paused
        playButton.setImage(playing ? Icon.bigPause : Icon.bigPlay, for: .normal)
        playButton.accessibilityLabel = playing ? "Pause" : "Play"
        if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
            spinner.startAnimating()
        } else if player.currentItem?.status == .readyToPlay {
            spinner.stopAnimating()
        }
        playButton.alpha = spinner.isAnimating ? 0 : 1
    }

    private func tick(_ secs: Double) {
        guard secs.isFinite, secs >= 0, player.currentItem?.status == .readyToPlay else { return }
        let state = player.timeControlStatus == .paused ? "paused" : "playing"
        let due = Date().timeIntervalSince(lastReport) > 10
        if isLive {
            if due, let path = livePath {
                lastReport = Date()
                api?.liveTimeline(sessionPath: path, session: session, state: state, timeMs: Int(secs * 1000))
            }
            return
        }
        // While a jump is loading, the player still reports the old time.
        if starting { return }
        if let target = seekTarget, !isNear(secs, target) { return }
        if !scrubbing {
            position = secs
            slider.value = Float(secs)
            nowLabel.text = timeString(secs)
        }
        let nearEnd = credits.map { secs >= $0 } ?? (duration > 60 && secs > duration - 30)
        if !locked, let i = intro, secs >= i.start, secs < i.end - 1 {
            showSkip("Skip intro") { [weak self] in self?.jump(to: i.end) }
        } else {
            skipButton.isHidden = true
        }
        if nearEnd, !locked, let next = nextEpisode {
            if nextCard.isHidden { nextCard.show(next) }
            nextCard.isHidden = false
        } else {
            nextCard.isHidden = true
        }
        if due {
            lastReport = Date()
            report(state)
        }
    }

    private func showSkip(_ title: String, _ action: @escaping () -> Void) {
        guard skipButton.isHidden || skipButton.title(for: .normal) != title else { return }
        skipButton.setTitle(title, for: .normal)
        skipButton.onTap = action
        skipButton.isHidden = false
    }

    private func reachedEnd() {
        if nextEpisode != nil { playNext() } else { close() }
    }

    private func show(error: String) {
        unlock()   // so the message can be closed
        spinner.stopAnimating()
        if errorView.superview == nil {
            view.center(errorView)
            errorView.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.8).isActive = true
            errorView.heightAnchor.constraint(equalToConstant: 170).isActive = true
        }
        playButton.isHidden = true
        errorView.message(error) { [weak self] in
            guard let self = self else { return }
            if let ch = self.channel { self.tune(ch) } else { self.startStream(at: self.position) }
        }
        setControls(visible: true)
    }

    private func clearError() {
        errorView.clear()
        playButton.isHidden = false
    }

    // MARK: Controls

    private func lock() {
        locked = true
        closePanel()
        skipButton.isHidden = true
        nextCard.isHidden = true
        setControls(visible: false)
        lockView.isHidden = false
        lockView.showButton()
    }

    private func unlock() {
        guard locked else { return }
        locked = false
        lockView.isHidden = true
        poke()
    }

    private func toggleControls() {
        if controls.alpha > 0 { setControls(visible: false) } else { poke() }
    }

    private func setControls(visible: Bool) {
        hideTimer?.invalidate()
        UIView.animate(withDuration: 0.2) { self.controls.alpha = visible ? 1 : 0 }
    }

    /// Shows the controls and hides them again after 4 seconds of playing.
    private func poke() {
        if isLive { updateText() }   // the programme may have changed, or captions turned up
        guard !locked else { return }
        setControls(visible: true)
        hideTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            guard let self = self, self.player.timeControlStatus == .playing, !self.scrubbing, self.presentedViewController == nil else { return }
            self.setControls(visible: false)
        }
    }

    private func togglePlay() {
        if player.timeControlStatus == .paused { player.play() } else { player.pause() }
        report(player.timeControlStatus == .paused ? "paused" : "playing")
        poke()
    }

    private func jump(to t: Double) {
        let target = min(max(t, 0), duration > 2 ? duration - 2 : .greatestFiniteMagnitude)
        position = target
        slider.value = Float(target)
        nowLabel.text = timeString(target)
        seekID += 1
        seekTarget = target
        let id = seekID
        spinner.startAnimating()
        let near = CMTime(seconds: 1, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: near, toleranceAfter: near) { [weak self] finished in
            DispatchQueue.main.async {
                guard let self = self, id == self.seekID, !self.closed else { return }   // a newer jump replaced this one
                guard finished else { return self.reopen(after: id) }
                self.stateChanged()
                // Make sure it stays there rather than springing back.
                self.check(id, after: 1, last: false)
                self.check(id, after: 4, last: true)
            }
        }
        // The server never sent that part of the video.
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self = self, id == self.seekID, let goal = self.seekTarget,
                  !self.isNear(self.player.currentTime().seconds, goal) else { return }
            self.reopen(after: id)
        }
    }

    /// Shows the picture for a time above the slider's knob, or hides it.
    private func showPreview(_ seconds: Double?) {
        guard let secs = seconds, let api = api, let part = item?.Media?.first?.Part?.first, part.indexes?.isEmpty == false else {
            preview.isHidden = true
            return
        }
        let track = slider.convert(slider.bounds, to: controls)
        let x = track.minX + track.width * CGFloat(secs / max(duration, 1))
        let half = preview.bounds.width / 2
        preview.center = CGPoint(x: min(max(x, half + 8), controls.bounds.width - half - 8), y: track.minY - preview.bounds.height / 2 - 8)
        preview.isHidden = false
        preview.show(secs) { api.previewURL(part, ms: $0) }
    }

    private func isNear(_ secs: Double, _ target: Double) -> Bool { secs > target - 4 && secs < target + 8 }

    private func check(_ id: Int, after delay: Double, last: Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self = self, id == self.seekID, let target = self.seekTarget, !self.closed else { return }
            if !self.isNear(self.player.currentTime().seconds, target) {
                self.reopen(after: id)
            } else if last {
                self.seekTarget = nil
            }
        }
    }

    /// The jump didn't work: opens a fresh stream at the chosen time instead.
    private func reopen(after id: Int) {
        guard id == seekID, let target = seekTarget, !closed else { return }
        guard localFile == nil else {
            seekTarget = nil
            return stateChanged()
        }
        let paused = player.timeControlStatus == .paused
        freeTranscoder()
        startStream(at: target, paused: paused)
    }

    /// Spreading two fingers fills the screen (cropping the edges); pinching shows the whole picture again.
    private func pinched(_ g: UIPinchGestureRecognizer) {
        guard g.state == .changed, abs(g.scale - 1) > 0.12 else { return }
        let fill = g.scale > 1
        g.scale = 1
        guard fill != (video.playerLayer.videoGravity == .resizeAspectFill) else { return }
        video.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        UserDefaults.standard.set(fill, forKey: "zoomToFill")
        flash(fill ? "Zoomed to fill" : "Whole picture")
    }

    private func seek(by delta: Double) {
        guard player.currentItem?.status == .readyToPlay else { return }
        jump(to: position + delta)
        flash(delta < 0 ? "−10 seconds" : "+10 seconds")
        poke()
    }

    /// Dragging up or down changes brightness on the left half of the screen and volume on the right half.
    private func dragged(_ g: UIPanGestureRecognizer) {
        let move = g.translation(in: view)
        if g.state == .ended, isLive, abs(move.x) > 70, abs(move.x) > abs(move.y) {
            return flick(by: move.x < 0 ? 1 : -1)
        }
        if g.state == .began { levelDrag = false }
        guard Self.levelSwipes, g.state == .changed, abs(move.y) > abs(move.x) else { return }
        if !levelDrag {
            // A short brush, or a drag from the edge where the hands rest, is an accident.
            let at = g.location(in: view)
            let start = CGPoint(x: at.x - move.x, y: at.y - move.y)
            guard abs(move.y) > 24, view.bounds.insetBy(dx: 40, dy: 32).contains(start) else { return }
            levelDrag = true
            return g.setTranslation(.zero, in: view)
        }
        g.setTranslation(.zero, in: view)
        let step = -move.y / max(view.bounds.height * 0.7, 1)
        if g.location(in: view).x < view.bounds.midX {
            UIScreen.main.brightness = min(max(UIScreen.main.brightness + step, 0), 1)
            flash("Brightness \(Int(UIScreen.main.brightness * 100))%")
        } else if let s = volumeView.subviews.compactMap({ $0 as? UISlider }).first {
            s.value = min(max(s.value + Float(step), 0), 1)
            s.sendActions(for: .touchUpInside)
            flash("Volume \(Int(s.value * 100))%")
        }
    }

    private func flash(_ text: String) {
        hud.text = text
        hud.isHidden = false
        hudTimer?.invalidate()
        hudTimer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: false) { [weak self] _ in self?.hud.isHidden = true }
    }

    private func rotate() {
        let next: UIInterfaceOrientation = view.bounds.width > view.bounds.height ? .portrait : .landscapeRight
        UIDevice.current.setValue(next.rawValue, forKey: "orientation")
        UIViewController.attemptRotationToDeviceOrientation()
        poke()
    }

    // MARK: Menus

    private func showQuality() {
        menu("Quality", from: qualityButton, Quality.all.map { q in
            Choice(title: q.label, checked: q.label == quality.label) { [weak self] in
                guard let self = self else { return }
                self.quality = q
                self.restart()
            }
        })
    }

    /// Captions inside the live stream itself, if the broadcast has any this device can show.
    private var captions: AVMediaSelectionGroup? {
        guard let it = player.currentItem, it.status == .readyToPlay,
              let g = it.asset.mediaSelectionGroup(forMediaCharacteristic: .legible), !g.options.isEmpty else { return nil }
        return g
    }

    private func showCaptions() {
        guard let it = player.currentItem, let group = captions else { return }
        let on = it.currentMediaSelection.selectedMediaOption(in: group)
        menu("Subtitles", from: tracksButton, [Choice(title: "Off", checked: on == nil) { it.select(nil, in: group) }]
            + group.options.map { o in Choice(title: o.displayName, checked: o == on) { it.select(o, in: group) } })
    }

    private func showTracks() {
        if isLive { return showCaptions() }
        let audio = streams(2), subs = streams(3)
        let currentAudio = audio.first { $0.selected == true }?.id ?? audio.first?.id
        let currentSub = subs.first { $0.selected == true }?.id
        var c = audio.map { s in
            Choice(title: "Audio: \(s.label)", checked: s.id == currentAudio) { [weak self] in self?.setTracks(audio: s.id, subtitle: nil) }
        }
        if !subs.isEmpty {
            c.append(Choice(title: "Subtitles: Off", checked: currentSub == nil) { [weak self] in self?.setTracks(audio: nil, subtitle: 0) })
        }
        c += subs.map { s in
            Choice(title: "Subtitles: \(s.label)", checked: s.id == currentSub) { [weak self] in self?.setTracks(audio: nil, subtitle: s.id) }
        }
        c.append(Choice(title: "Find subtitles online…") { [weak self] in self?.findSubtitles() })
        menu("Audio & Subtitles", from: tracksButton, c)
    }

    private func findSubtitles() {
        guard let api = api, let it = item else { return }
        let id = loadID, language = Locale.current.languageCode ?? "en"
        flash("Searching…")
        api.findSubtitles(it.ratingKey, language: language) { [weak self] result in
            guard let self = self, id == self.loadID, !self.closed, self.presentedViewController == nil else { return }
            switch result {
            case .failure(let e):
                self.alert(e.localizedDescription + "\n\nOnly the server's owner can add subtitles.", title: "Couldn't search")
            case .success(let hits):
                guard !hits.isEmpty else { return self.alert("No subtitles were found online for this title.") }
                self.menu("Subtitles found", from: self.tracksButton, hits.prefix(12).map { h in
                    Choice(title: h.label) { [weak self] in self?.add(h, to: it) }
                })
            }
        }
    }

    /// Asks the server to fetch a subtitle, then waits for it to appear and turns it on.
    private func add(_ hit: SubtitleHit, to it: PlexItem) {
        guard let api = api else { return }
        let id = loadID, before = Set(streams(3).map { $0.id })
        flash("Adding…")
        api.addSubtitle(it.ratingKey, hit) { [weak self] result in
            guard let self = self, id == self.loadID, !self.closed else { return }
            if case .failure(let e) = result { return self.alert(e.localizedDescription) }
            self.waitForSubtitle(it, before: before, id: id, tries: 10)
        }
    }

    private func waitForSubtitle(_ it: PlexItem, before: Set<Int>, id: Int, tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self = self, let api = self.api, id == self.loadID, !self.closed else { return }
            api.metadata(it.ratingKey, markers: true) { [weak self] result in
                guard let self = self, id == self.loadID, !self.closed else { return }
                let subs = result.value?.Media?.first?.Part?.first?.Stream?.filter { $0.streamType == 3 } ?? []
                if let new = subs.first(where: { !before.contains($0.id) }) {
                    self.setTracks(audio: nil, subtitle: new.id)
                } else if tries > 1 {
                    self.waitForSubtitle(it, before: before, id: id, tries: tries - 1)
                } else {
                    self.alert("The server hasn't added that subtitle yet. Try again in a minute, or pick another.")
                }
            }
        }
    }

    private func setTracks(audio: Int?, subtitle: Int?) {
        guard let api = api, let it = item, let part = it.Media?.first?.Part?.first?.id else { return }
        let id = loadID
        api.setStreams(partID: part, audio: audio, subtitle: subtitle) { [weak self] result in
            guard let self = self, id == self.loadID, !self.closed else { return }
            if case .failure(let e) = result { return self.alert(e.localizedDescription) }
            api.metadata(it.ratingKey, markers: true) { [weak self] result in
                guard let self = self, id == self.loadID, !self.closed else { return }
                if let fresh = result.value { self.item = fresh }
                if audio != nil { self.forceTranscode = true }   // the server has to pick the other audio track
                self.restart()
            }
        }
    }

    /// Starts the same item again at the current position, with the new settings.
    private func restart() {
        let at = position
        endSession()
        startStream(at: at)
    }

    private func showList() {
        if isLive {
            showChannels()
        } else {
            showEpisodes()
        }
    }

    private func showChannels() {
        guard panel == nil else { return }
        let p = ChannelPanel(channels: channels, playing: channel)
        let close = { [weak self] in
            self?.closePanel()
            self?.poke()
        }
        p.onClose = close
        p.onPick = { [weak self] ch in
            self?.closePanel()
            self?.tune(ch)
            self?.poke()
        }
        slideIn(p, onClose: close)
        p.scrollToPlaying()
        // Refresh the guide, which may be from hours ago.
        api?.liveChannels { [weak self, weak p] result in
            guard let self = self, let fresh = result.value, !fresh.isEmpty else { return }
            self.channels = fresh
            if let same = fresh.first(where: { $0.id == self.channel?.id }) { self.channel = same }
            p?.update(fresh)
            self.updateText()
        }
    }

    private func showEpisodes() {
        guard panel == nil else { return }
        let p = EpisodePanel(episodes: episodes, playing: item)
        let close = { [weak self] in
            self?.closePanel()
            self?.poke()
        }
        p.onClose = close
        p.onPick = { [weak self] ep in self?.playEpisode(ep) }
        p.seasonButton.onTap = { [weak self, weak p] in
            guard let self = self, let p = p else { return }
            self.menu("Season", from: p.seasonButton, p.seasons.map { s in
                Choice(title: EpisodePanel.title(s), checked: p.isShowing(s)) { [weak p] in p?.show(season: s) }
            })
        }
        slideIn(p, onClose: close)
        p.show(season: item?.parentIndex)   // now that it has a size, scroll to the current episode
    }

    /// Puts a panel over the right side of the video. Tapping the video beside it closes it.
    private func slideIn(_ p: UIView, onClose: @escaping () -> Void) {
        let backdrop = UIView()
        backdrop.addGestureRecognizer(TapGesture { _ in onClose() })
        view.fill(with: backdrop)
        p.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(p)
        let width = p.widthAnchor.constraint(equalToConstant: 440)
        width.priority = UILayoutPriority(900)
        NSLayoutConstraint.activate([
            p.topAnchor.constraint(equalTo: view.topAnchor),
            p.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            p.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            p.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -40),
            width,
        ])
        panel = p
        panelBackdrop = backdrop
        setControls(visible: false)
        view.layoutIfNeeded()
    }

    private func closePanel() {
        panel?.removeFromSuperview()
        panelBackdrop?.removeFromSuperview()
        panel = nil
        panelBackdrop = nil
    }

    private func playEpisode(_ ep: PlexItem) {
        endSession()
        localFile = DownloadManager.shared.localURL(for: ep.ratingKey)
        forceTranscode = false
        forceVideo = false
        load(ep, resumeAt: nil)
    }

    private func playNext() {
        if let next = nextEpisode { playEpisode(next) }
    }

    // MARK: Playback info

    private func toggleStats() {
        stats.isHidden.toggle()
        statsTimer?.invalidate()
        guard !stats.isHidden else { return }
        askServer()
        showStats()
        var n = 0
        statsTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            n += 1
            if n % 3 == 0 { self?.askServer() }
            self?.showStats()
        }
    }

    private func showStats() {
        var out: [String] = []
        func add(_ k: String, _ v: String?) { if let v = v, !v.isEmpty { out.append("  \(k): \(v)  ") } }
        let s = serverInfo
        add("Playing", badge.text)
        if let m = item?.Media?.first {
            let size = m.width.flatMap { w in m.height.map { "\(w)×\($0)" } }
            add("Original", [m.videoCodec?.uppercased(), size, m.audioCodec?.uppercased(),
                             m.bitrate.map { String(format: "%.1f Mbps", Double($0) / 1000) }].compactMap { $0 }.joined(separator: " · "))
        }
        add("Server sends", [s["ts.videoCodec"]?.uppercased(), s["ts.audioCodec"]?.uppercased()].compactMap { $0 }.joined(separator: " · "))
        if let sp = s["ts.speed"].flatMap({ Double($0) }) { add("Transcode speed", String(format: "%.1f×", sp)) }
        if let p = player.currentItem {
            let size = p.presentationSize
            if size.width > 0 { add("On screen", "\(Int(size.width))×\(Int(size.height))") }
            let now = player.currentTime()
            if let r = p.loadedTimeRanges.map({ $0.timeRangeValue }).first(where: { $0.containsTime(now) }) {
                add("Buffered ahead", String(format: "%.0f s", max(r.end.seconds - now.seconds, 0)))
            }
            if let e = p.accessLog()?.events.last {
                if e.observedBitrate > 0 { add("Download speed", String(format: "%.1f Mbps", e.observedBitrate / 1_000_000)) }
                add("Dropped frames", "\(max(e.numberOfDroppedVideoFrames, 0))")
                add("Stalls", "\(max(e.numberOfStalls, 0))")
            }
        }
        add("Server", api.map { "\($0.conn.name) (\($0.conn.baseURL.host ?? ""))" })
        stats.text = out.joined(separator: "\n")
    }

    // MARK: Reporting and closing

    private func report(_ state: String) {
        guard let api = api, let it = item, !isLive, player.currentItem?.status == .readyToPlay else { return }
        let secs = seekTarget ?? (starting ? position : player.currentTime().seconds)
        guard secs.isFinite, secs > 0 else { return }
        api.timeline(ratingKey: it.ratingKey, state: state, timeMs: Int(secs * 1000), durationMs: Int(duration * 1000))
    }

    private func freeTranscoder() {
        if isTranscode, !isLive { api?.stopTranscode(session: session) }
        isTranscode = false
    }

    /// Reports where the current item stopped and frees the server's transcoder.
    private func endSession() {
        guard let it = item, player.currentItem != nil else { return }
        report("stopped")
        let secs = player.currentTime().seconds
        if duration > 0, secs.isFinite, secs / duration > 0.9 { api?.setWatched(it.ratingKey, true) }
        freeTranscoder()
        player.pause()
        statusObservation = nil
        itemObservers.removeAll()
        player.replaceCurrentItem(with: nil)
    }

    func close() {
        guard !closed else { return }
        if isLive { player.pause() } else { endSession() }
        closed = true
        releaseTuner()
        if let o = timeObserver { player.removeTimeObserver(o) }
        timeObserver = nil
        stateObservation = nil
        statusObservation = nil
        itemObservers.removeAll()
        [hideTimer, statsTimer, hudTimer, flickTimer].forEach { $0?.invalidate() }
        player.replaceCurrentItem(with: nil)
        UIScreen.main.brightness = startBrightness
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if Self.current === self { Self.current = nil }
        presentingViewController?.dismiss(animated: true)
        App.shared.playbackEnded()
    }

    // MARK: Mini player (iPad)

    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        presentingViewController?.dismiss(animated: true)   // `current` keeps this player alive
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        guard !closed, presentingViewController == nil,
              let root = UIApplication.shared.delegate?.window??.rootViewController, root.presentedViewController == nil else {
            return completionHandler(false)
        }
        root.present(self, animated: true) { completionHandler(true) }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        // Closed with its own X rather than reopened: end playback.
        if presentingViewController == nil { close() }
    }
}
