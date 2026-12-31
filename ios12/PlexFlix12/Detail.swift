import UIKit

/// Picture, description and buttons at the top of a movie or show.
final class DetailHeaderCell: UITableViewCell {
    let art = ArtView()
    let title = makeLabel(nil, 26, .heavy, lines: 0)
    let meta = makeLabel(nil, 13, .regular, .dim)
    let line = ProgressLine()
    let summary = makeLabel(nil, 15, .regular, UIColor(white: 0.85, alpha: 1), lines: 0)
    let cast = makeLabel(nil, 13, .regular, .dim, lines: 0)
    let play = makeButton("Play", icon: Icon.play, background: .white, color: .black)
    let download = makeButton("Download")
    let watched = makeButton("Mark watched")
    let restart = makeButton("Start over")
    let season = makeButton("Season")

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .page
        selectionStyle = .none
        art.size(nil, UIDevice.current.userInterfaceIdiom == .pad ? 380 : 210)
        for b in [play, download, watched, restart, season] { b.size(nil, 44) }
        let text = stack(.vertical, 12, [title, meta, play, line, download,
                                         stack(.horizontal, 10, [watched, restart], distribute: .fillEqually),
                                         summary, cast, season])
        text.isLayoutMarginsRelativeArrangement = true
        text.layoutMargins = UIEdgeInsets(top: 0, left: 16, bottom: 12, right: 16)
        contentView.fill(with: stack(.vertical, 14, [art, text]))
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

final class DetailViewController: RowsViewController {
    private let ratingKey: String
    private var item: PlexItem?
    private var episodes: [PlexItem] = []
    private var season: Int?

    init(ratingKey: String) {
        self.ratingKey = ratingKey
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private var isShow: Bool { item?.type == "show" }
    private var seasons: [Int] { Array(Set(episodes.compactMap { $0.parentIndex })).sorted() }
    private var visible: [PlexItem] { episodes.filter { $0.parentIndex == season } }
    private var nextUp: PlexItem? { isShow ? PlexServer.nextUp(in: episodes) : item }

    override func viewDidLoad() {
        super.viewDidLoad()
        table.separatorStyle = .none
        table.estimatedRowHeight = 160
        table.register(DetailHeaderCell.self, forCellReuseIdentifier: "header")
        table.refreshControl = RefreshControl { [weak self] in self?.load() }
        observers.on(.watchStateChanged) { [weak self] in self?.load() }
        observers.on(.downloadsChanged) { [weak self] in self?.table.reloadData() }
        load()
    }

    private func load() {
        guard let api = App.shared.api else { return }
        if item == nil { status.loading() }
        api.metadata(ratingKey) { [weak self] result in
            switch result {
            case .failure(let e):
                self?.failed(e)
            case .success(let loaded):
                guard loaded.type == "show" else { self?.show(loaded, []); return }
                api.allLeaves(loaded.ratingKey) { [weak self] result in
                    switch result {
                    case .failure(let e): self?.failed(e)
                    case .success(let eps): self?.show(loaded, eps)
                    }
                }
            }
        }
    }

    private func failed(_ e: Error) {
        table.refreshControl?.endRefreshing()
        if item == nil {
            status.message(e.localizedDescription) { [weak self] in self?.load() }
        } else {
            alert(e.localizedDescription)
        }
    }

    private func show(_ loaded: PlexItem, _ eps: [PlexItem]) {
        item = loaded
        episodes = eps
        if season.map({ seasons.contains($0) }) != true { season = nextUp?.parentIndex ?? seasons.first }
        status.clear()
        table.refreshControl?.endRefreshing()
        table.reloadData()
    }

    private func seasonTitle(_ s: Int?) -> String { s == 0 ? "Specials" : "Season \(s ?? 1)" }

    // MARK: Table

    func numberOfSections(in tableView: UITableView) -> Int { item == nil ? 0 : 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : visible.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "header", for: indexPath)
            if let c = cell as? DetailHeaderCell, let item = item { fill(c, item) }
            return cell
        }
        let ep = visible[indexPath.row], c = row(indexPath)
        c.art.show(ep.thumb, 260, 146)
        c.line.fraction = ep.progressFraction
        c.title.text = "\(ep.index ?? 0). \(ep.title)"
        c.subtitle.text = [formatDuration(ep.duration), ep.isWatched ? "Watched" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
        c.summary.text = ep.summary
        c.summary.isHidden = (ep.summary ?? "").isEmpty
        c.showDownload(ep, from: self)
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        super.tableView(tableView, didSelectRowAt: indexPath)
        if indexPath.section == 1 { App.shared.play(visible[indexPath.row], from: self) }
    }

    private func fill(_ c: DetailHeaderCell, _ item: PlexItem) {
        c.art.show(item.art ?? item.thumb, 1024, 576)
        c.title.text = item.title
        c.meta.text = item.metaLine
        c.summary.text = item.summary
        c.summary.isHidden = (item.summary ?? "").isEmpty
        c.cast.text = item.castLine
        c.cast.isHidden = item.castLine == nil

        let target = nextUp
        let started = (target?.viewOffset ?? 0) > 0
        c.play.isHidden = target == nil
        c.line.fraction = target?.progressFraction
        c.restart.isHidden = !started
        c.play.setTitle((started ? "Resume" : "Play") + (target?.type == "episode" ? " \(target?.episodeLabel ?? "")" : ""), for: .normal)
        if let t = target {
            c.play.onTap = { [weak self] in if let self = self { App.shared.play(t, from: self) } }
            c.restart.onTap = { [weak self] in if let self = self { App.shared.play(t, fromStart: true, from: self) } }
        }

        // Shows list their downloads per episode below.
        let state = DownloadManager.shared.state(for: item)
        c.download.isHidden = isShow
        c.download.isEnabled = state != .unsupported
        c.download.setTitleColor(state == .unsupported ? .dim : .white, for: .normal)
        switch state {
        case .none: c.download.setTitle("Download", for: .normal)
        case .downloading(let p): c.download.setTitle("Downloading \(Int(p * 100))% · tap to cancel", for: .normal)
        case .done: c.download.setTitle("Downloaded", for: .normal)
        case .unsupported: c.download.setTitle("Can't be downloaded for this device", for: .normal)
        }
        c.download.onTap = { [weak self] in
            switch state {
            case .none: if let api = App.shared.api { DownloadManager.shared.start(item, api: api) }
            case .downloading: DownloadManager.shared.cancel(item.ratingKey)
            case .done: if let self = self { App.shared.play(item, from: self) }
            case .unsupported: break
            }
        }

        c.watched.setTitle(item.isWatched ? "Mark unwatched" : "Mark watched", for: .normal)
        c.watched.onTap = { [weak self] in
            App.shared.api?.setWatched(item.ratingKey, !item.isWatched) { result in
                if case .failure(let e) = result { self?.alert(e.localizedDescription) }
                NotificationCenter.default.post(name: .watchStateChanged, object: nil)
            }
        }

        c.season.isHidden = !isShow || seasons.isEmpty
        c.season.setTitle(seasonTitle(season) + "  ▾", for: .normal)
        c.season.onTap = { [weak self, weak c] in
            guard let self = self, let source = c?.season else { return }
            self.menu("Season", from: source, self.seasons.map { s in
                Choice(title: self.seasonTitle(s), checked: s == self.season) { [weak self] in
                    self?.season = s
                    self?.table.reloadData()
                }
            })
        }
    }
}
