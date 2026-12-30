import UIKit

/// A grid of posters, used by Search and by each library.
class GridViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var items: [PlexItem] = []
    let status = StatusView()
    let grid = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewFlowLayout())

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .page
        grid.backgroundColor = .page
        grid.alwaysBounceVertical = true
        grid.keyboardDismissMode = .onDrag
        grid.dataSource = self
        grid.delegate = self
        grid.register(ItemCell.self, forCellWithReuseIdentifier: "item")
        view.fill(with: grid)
        view.fill(with: status, safeArea: true)
        status.isUserInteractionEnabled = true
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        grid.collectionViewLayout.invalidateLayout()
    }

    func reachedEnd() {}

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "item", for: indexPath)
        (cell as? ItemCell)?.show(items[indexPath.item], wide: false)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        if indexPath.item >= items.count - 12 { reachedEnd() }
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let width = collectionView.bounds.width - 32
        let columns = max(floor((width + 10) / 130), 3)
        let w = floor((width - 10 * (columns - 1)) / columns)
        return CGSize(width: w, height: w * 1.5 + 22)
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        insetForSectionAt section: Int) -> UIEdgeInsets {
        UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        minimumLineSpacingForSectionAt section: Int) -> CGFloat { 14 }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        openDetail(items[indexPath.item].detailKey)
    }
}

final class LibraryViewController: GridViewController {
    private let section: PlexSection
    private var total = Int.max
    private var loading = false

    init(section: PlexSection) {
        self.section = section
        super.init(nibName: nil, bundle: nil)
        title = section.title
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        more()
    }

    override func reachedEnd() { more() }

    private func more() {
        guard !loading, items.count < total, let api = App.shared.api else { return }
        loading = true
        if items.isEmpty { status.loading() }
        api.sectionItems(section.key, start: items.count, size: 60) { [weak self] result in
            guard let self = self else { return }
            self.loading = false
            switch result {
            case .success(let page):
                self.items += page.items
                self.total = page.items.isEmpty ? self.items.count : page.total
                if self.items.isEmpty { self.status.message("This library is empty.") } else { self.status.clear() }
                self.grid.reloadData()
            case .failure(let e):
                if self.items.isEmpty { self.status.message(e.localizedDescription) { [weak self] in self?.more() } }
            }
        }
    }
}

final class SearchViewController: GridViewController, UISearchBarDelegate {
    private let bar = UISearchBar()
    private var pending: DispatchWorkItem?
    private var query = ""

    override func viewDidLoad() {
        super.viewDidLoad()
        bar.placeholder = "Movies, shows, episodes"
        bar.barStyle = .black
        bar.keyboardAppearance = .dark
        bar.autocorrectionType = .no
        bar.delegate = self
        navigationItem.titleView = bar
        status.message("Search your Plex libraries")
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) { searchBar.resignFirstResponder() }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        pending?.cancel()
        query = searchText.trimmingCharacters(in: .whitespaces)
        guard query.count >= 2 else {
            items = []
            grid.reloadData()
            return status.message("Search your Plex libraries")
        }
        let work = DispatchWorkItem { [weak self] in self?.search() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func search() {
        guard let api = App.shared.api else { return }
        let q = query
        if items.isEmpty { status.loading() }
        api.search(q) { [weak self] result in
            guard let self = self, self.query == q else { return }
            switch result {
            case .success(let found):
                self.items = found
                if found.isEmpty { self.status.message("No results for “\(q)”") } else { self.status.clear() }
            case .failure(let e):
                self.items = []
                self.status.message(e.localizedDescription) { [weak self] in self?.search() }
            }
            self.grid.reloadData()
        }
    }
}

// MARK: - Row with a picture, used by Live TV, Downloads and episode lists

final class MediaRowCell: UITableViewCell {
    let art = ArtView(corner: 5)
    let line = ProgressLine()
    let title = makeLabel(nil, 15, .semibold, lines: 2)
    let subtitle = makeLabel(nil, 13, .regular, .dim, lines: 2)
    let summary = makeLabel(nil, 12, .regular, .dim, lines: 3)
    let button = iconButton(Icon.download, label: "Download")

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .page
        let bg = UIView()
        bg.backgroundColor = .card
        selectedBackgroundView = bg
        art.size(120, 68)
        line.attach(to: art)
        let top = stack(.horizontal, 12, [art, stack(.vertical, 3, [title, subtitle]), button], align: .center)
        contentView.fill(with: stack(.vertical, 8, [top, summary]), inset: UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 8))
        button.setContentHuggingPriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Sets the button to download, cancel or "downloaded" for this item.
    func showDownload(_ item: PlexItem, from vc: UIViewController) {
        let state = DownloadManager.shared.state(for: item)
        button.isHidden = state == .unsupported
        button.tintColor = .white
        switch state {
        case .downloading:
            button.setImage(Icon.stop, for: .normal)
            button.accessibilityLabel = "Cancel download"
        case .done:
            button.setImage(Icon.check, for: .normal)
            button.tintColor = .brand
            button.accessibilityLabel = "Downloaded"
        default:
            button.setImage(Icon.download, for: .normal)
            button.accessibilityLabel = "Download"
        }
        button.onTap = { [weak vc] in
            switch state {
            case .none: if let api = App.shared.api { DownloadManager.shared.start(item, api: api) }
            case .downloading: DownloadManager.shared.cancel(item.ratingKey)
            case .done: if let vc = vc { App.shared.play(item, from: vc) }
            case .unsupported: break
            }
        }
    }
}

class RowsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    let table = UITableView(frame: .zero, style: .plain)
    let status = StatusView()
    let observers = Observers()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .page
        table.backgroundColor = .page
        table.separatorColor = UIColor(white: 0.15, alpha: 1)
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 90
        table.tableFooterView = UIView()
        table.dataSource = self
        table.delegate = self
        table.register(MediaRowCell.self, forCellReuseIdentifier: "row")
        view.fill(with: table)
        view.fill(with: status, safeArea: true)
        status.isUserInteractionEnabled = true
    }

    func row(_ indexPath: IndexPath) -> MediaRowCell {
        // "row" is always registered as a MediaRowCell above.
        table.dequeueReusableCell(withIdentifier: "row", for: indexPath) as! MediaRowCell
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 0 }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { row(indexPath) }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
    }
}

final class LiveTVViewController: RowsViewController {
    private var channels: [LiveChannel] = []
    private var loaded = Date.distantPast
    private var loadID = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        table.refreshControl = RefreshControl { [weak self] in self?.load() }
        observers.on(.serverChanged) { [weak self] in
            self?.channels = []
            self?.table.reloadData()
            self?.loaded = .distantPast
            if self?.view.window != nil { self?.load() }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if Date().timeIntervalSince(loaded) > 300 { load() }
    }

    private func load() {
        guard let api = App.shared.api else { return }
        loadID += 1
        let id = loadID
        if channels.isEmpty { status.loading() }
        api.liveChannels { [weak self] result in
            guard let self = self, id == self.loadID else { return }
            self.table.refreshControl?.endRefreshing()
            switch result {
            case .success(let c):
                self.channels = c
                self.loaded = Date()
                if c.isEmpty { self.status.message("No channels found.") } else { self.status.clear() }
            case .failure(let e):
                self.channels = []
                self.status.message(e.localizedDescription) { [weak self] in self?.load() }
            }
            self.table.reloadData()
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { channels.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let ch = channels[indexPath.row], c = row(indexPath)
        c.art.show(ch.thumb, 240, 136)
        c.line.fraction = ch.now?.progress(at: Date())
        c.title.text = (ch.number.isEmpty ? "" : ch.number + "  ") + ch.title
        c.subtitle.text = [ch.now?.title, ch.next.map { "Next: \($0.title)" }].compactMap { $0 }.joined(separator: "\n")
        if ch.now == nil && ch.next == nil { c.subtitle.text = "No guide information" }
        c.summary.isHidden = true
        c.button.isHidden = true
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        super.tableView(tableView, didSelectRowAt: indexPath)
        App.shared.playLive(channels[indexPath.row], channels: channels, from: self)
    }
}

final class DownloadsViewController: RowsViewController {
    private var records: [DownloadManager.Record] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        observers.on(.downloadsChanged) { [weak self] in self?.reload() }
        reload()
    }

    private func reload() {
        guard !table.isEditing else { return }   // don't close a half-open Delete swipe
        records = DownloadManager.shared.records
        if records.isEmpty {
            status.message("Nothing downloaded yet. Tap the download icon on a movie or episode.\n\n"
                + "MP4, M4V and MOV files this device can play may be downloaded; others stream only.")
        } else {
            status.clear()
        }
        table.reloadData()
        if let e = DownloadManager.shared.lastError {
            DownloadManager.shared.lastError = nil
            if view.window != nil { alert(e) }
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { records.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let r = records[indexPath.row], c = row(indexPath)
        c.art.show(r.item.landscapePath, 240, 136)
        c.title.text = r.item.type == "episode" ? "\(r.item.displayTitle) · \(r.item.episodeLabel)" : r.item.title
        let size = r.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? ""
        if case .downloading(let p) = DownloadManager.shared.state(for: r.item) {
            c.line.fraction = p
            c.subtitle.text = "Downloading \(Int(p * 100))% · \(size)"
        } else {
            c.line.fraction = nil
            c.subtitle.text = [formatDuration(r.item.duration), size].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        c.summary.isHidden = true
        c.showDownload(r.item, from: self)
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        super.tableView(tableView, didSelectRowAt: indexPath)
        let item = records[indexPath.row].item
        if DownloadManager.shared.state(for: item) == .done { App.shared.play(item, from: self) }
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let id = records[indexPath.row].id
        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            DownloadManager.shared.delete(id)
            done(true)
            self?.table.isEditing = false
            self?.reload()
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }
}

// MARK: - More

final class MoreViewController: UITableViewController {
    private struct Row {
        let title: String
        var detail: String?
        var checked = false
        var arrow = false
        var color: UIColor = .white
        var action: (() -> Void)?
    }

    private var groups: [(title: String?, footer: String?, rows: [Row])] = []
    private var sections: [PlexSection] = []
    private var note: String?
    private let observers = Observers()

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = .page
        tableView.separatorColor = UIColor(white: 0.22, alpha: 1)
        observers.on(.serverChanged) { [weak self] in self?.load() }
        observers.on(.updateFound) { [weak self] in self?.build() }
        build()
        load()
    }

    private func load() {
        App.shared.api?.sections { [weak self] in
            if let s = $0.value { self?.sections = s }
            self?.build()
        }
        App.shared.loadServers { [weak self] _ in self?.build() }
    }

    private func build() {
        let app = App.shared
        let libraries = sections.map { s in
            Row(title: s.title, arrow: true) { [weak self] in
                self?.navigationController?.pushViewController(LibraryViewController(section: s), animated: true)
            }
        }
        var servers = app.servers.map { s -> Row in
            let on = s.clientIdentifier == app.server?.machineID
            return Row(title: s.name, detail: on ? app.server?.baseURL.host : (s.owned == false ? "Shared with you" : nil), checked: on) { [weak self] in
                self?.connect { app.use(s, done: $0) }
            }
        }
        servers.append(Row(title: "Reconnect") { [weak self] in self?.connect { app.reconnect(done: $0) } })

        let update: Row
        if let u = app.update {
            update = Row(title: "Get PlexFlix build \(u.build)", color: .brand) { UIApplication.shared.open(u.page) }
        } else {
            update = Row(title: "Check for updates") { [weak self] in self?.checkForUpdates() }
        }
        groups = [
            ("Libraries", nil, libraries),
            ("Profile", nil, [Row(title: "Switch profile", detail: app.profileName, arrow: true) { app.switchProfile() }]),
            ("Server", nil, servers),
            ("App", note ?? "iOS 12 version, build \(Updates.currentBuild).", [update]),
            (nil, "PlexFlix · unofficial Plex client", [Row(title: "Sign out", color: .brand) { [weak self] in self?.confirmSignOut() }]),
        ]
        tableView.reloadData()
    }

    private func connect(_ work: (@escaping Done<Void>) -> Void) {
        work { [weak self] result in
            if case .failure(let e) = result { self?.alert(e.localizedDescription) }
            self?.build()
        }
    }

    private func checkForUpdates() {
        Updates.latest { [weak self] result in
            switch result {
            case .failure: self?.note = "Couldn't check for updates right now."
            case .success(let r):
                if let r = r, r.build > Updates.currentBuild { return App.shared.update = r }
                self?.note = "You're on the latest version."
            }
            self?.build()
        }
    }

    private func confirmSignOut() {
        let a = UIAlertController(title: "Sign out of Plex?", message: nil, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Sign out", style: .destructive) { _ in App.shared.signOut() })
        present(a, animated: true)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { groups.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { groups[section].rows.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { groups[section].title }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? { groups[section].footer }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let r = groups[indexPath.section].rows[indexPath.row]
        let c = tableView.dequeueReusableCell(withIdentifier: "more") ?? UITableViewCell(style: .value1, reuseIdentifier: "more")
        c.backgroundColor = UIColor(white: 0.1, alpha: 1)
        c.textLabel?.text = r.title
        c.textLabel?.textColor = r.color
        c.detailTextLabel?.text = r.detail
        c.detailTextLabel?.textColor = .dim
        c.tintColor = .brand
        c.accessoryType = r.checked ? .checkmark : (r.arrow ? .disclosureIndicator : .none)
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        groups[indexPath.section].rows[indexPath.row].action?()
    }
}
