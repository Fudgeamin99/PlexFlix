import UIKit

/// Poster with a title, or a wide picture with a title and "S2:E4 · 23m left".
final class ItemCell: UICollectionViewCell {
    private let art = ArtView(corner: 6)
    private let line = ProgressLine()
    private let title = makeLabel(nil, 13, .semibold)
    private let subtitle = makeLabel(nil, 12, .regular, .dim)

    override init(frame: CGRect) {
        super.init(frame: frame)
        line.attach(to: art)
        art.setContentHuggingPriority(.defaultLow, for: .vertical)
        art.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        art.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        title.setContentHuggingPriority(.required, for: .vertical)
        subtitle.setContentHuggingPriority(.required, for: .vertical)
        contentView.fill(with: stack(.vertical, 4, [art, title, subtitle]))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.6 : 1 } }

    func show(_ item: PlexItem, wide: Bool) {
        if wide { art.show(item.landscapePath, 336, 188) } else { art.show(item.posterPath, 240, 360) }
        line.fraction = item.progressFraction
        title.text = item.displayTitle
        subtitle.text = item.cardSubtitle
        subtitle.isHidden = !wide
        isAccessibilityElement = true
        accessibilityLabel = [item.displayTitle, item.cardSubtitle].joined(separator: ", ")
    }
}

/// One library, A to Z, fetched a page at a time as it is scrolled.
final class LibraryPager {
    let section: PlexSection
    private(set) var items: [PlexItem] = []
    private(set) var failed = false
    private(set) var done = false
    private var loading = false
    private var fetched = 0
    private var seen = Set<String>()
    var onChange: (() -> Void)?

    init(section: PlexSection) { self.section = section }

    var isEmpty: Bool { done && items.isEmpty }

    func more() {
        guard !loading, !done, let api = App.shared.api else { return }
        loading = true
        failed = false
        api.sectionItems(section, start: fetched, size: 60) { [weak self] result in
            guard let self = self else { return }
            self.loading = false
            switch result {
            case .success(let page):
                self.fetched += page.items.count
                // The list can shift between pages if the server adds something meanwhile.
                self.items += page.items.filter { self.seen.insert($0.ratingKey).inserted }
                self.done = page.items.isEmpty || self.fetched >= page.total
            case .failure:
                self.failed = true
            }
            self.onChange?()
        }
    }
}

/// A line of posters in the wall that shows a whole library.
final class PosterRowCell: UITableViewCell {
    static let gap: CGFloat = 14
    private let row = stack(.horizontal, 10, [], distribute: .fillEqually)
    private var posters: [ItemCell] = []
    private var items: [PlexItem] = []
    private var onPick: ((PlexItem) -> Void)?

    static func columns(_ width: CGFloat) -> Int { Int(max(floor((width - 22) / 130), 3)) }

    static func height(_ width: CGFloat) -> CGFloat {
        let n = CGFloat(columns(width))
        return floor((width - 32 - 10 * (n - 1)) / n) * 1.5 + 22 + gap
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .page
        selectionStyle = .none
        contentView.fill(with: row, inset: UIEdgeInsets(top: 0, left: 16, bottom: Self.gap, right: 16))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ items: [PlexItem], columns: Int, onPick: @escaping (PlexItem) -> Void) {
        self.items = items
        self.onPick = onPick
        while posters.count < columns {
            let i = posters.count
            let p = ItemCell(frame: .zero)
            p.addGestureRecognizer(TapGesture { [weak self] _ in
                guard let self = self, i < self.items.count else { return }
                self.onPick?(self.items[i])
            })
            posters.append(p)
            row.addArrangedSubview(p)
        }
        while posters.count > columns { posters.removeLast().removeFromSuperview() }
        for (i, p) in posters.enumerated() {
            let on = i < items.count
            p.alpha = on ? 1 : 0   // keeps its place, so the last line still lines up
            p.isUserInteractionEnabled = on
            p.accessibilityElementsHidden = !on
            if on { p.show(items[i], wide: false) }
        }
    }
}

/// "All Films" with a link on the right, above the wall.
final class WallTitleCell: UITableViewCell {
    private let title = makeLabel(nil, 18, .bold)
    let link = makeButton("Sort and filter ›", background: .clear, color: UIColor(white: 0.8, alpha: 1))

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .page
        selectionStyle = .none
        link.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        link.setContentCompressionResistancePriority(.required, for: .horizontal)
        link.setContentHuggingPriority(.required, for: .horizontal)
        contentView.fill(with: stack(.horizontal, 8, [title, link]), inset: UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 2))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ section: PlexSection) { title.text = "All \(section.title)" }
}

/// Under the wall while there is more to fetch: a spinner, or a button if it failed.
final class WallEndCell: UITableViewCell {
    private let status = StatusView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .page
        selectionStyle = .none
        contentView.fill(with: status)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(failed: Bool, retry: @escaping () -> Void) {
        if failed { status.message("Couldn't load the rest.", onRetry: retry) } else { status.loading() }
    }
}

/// One titled row that scrolls sideways.
final class HubCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let title = makeLabel(nil, 18, .bold)
    private let grid: UICollectionView
    private let seeAll = makeButton("See all ›", background: .clear, color: UIColor(white: 0.8, alpha: 1))
    private var titleEnd: NSLayoutConstraint?
    private var hub: PlexHub?
    var onPick: ((PlexItem, UIView) -> Void)?
    /// Set for a whole library: opens its own page.
    var onSeeAll: (() -> Void)? {
        didSet {
            seeAll.isHidden = onSeeAll == nil
            seeAll.onTap = onSeeAll
            titleEnd?.constant = onSeeAll == nil ? -16 : -100
        }
    }
    /// Set for a whole library: called when the end of what has been fetched is close.
    var onNearEnd: (() -> Void)?

    static func height(for hub: PlexHub) -> CGFloat { hub.isContinue ? 188 : 236 }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 10
        layout.sectionInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .page
        selectionStyle = .none
        grid.backgroundColor = .page
        grid.showsHorizontalScrollIndicator = false
        grid.dataSource = self
        grid.delegate = self
        grid.register(ItemCell.self, forCellWithReuseIdentifier: "item")
        contentView.fill(with: grid, inset: UIEdgeInsets(top: 34, left: 0, bottom: 12, right: 0))
        title.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(title)
        seeAll.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        seeAll.isHidden = true
        seeAll.size(nil, 34)
        contentView.addSubview(seeAll)
        let end = title.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16)
        titleEnd = end
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            title.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            end,
            seeAll.topAnchor.constraint(equalTo: contentView.topAnchor, constant: -2),
            seeAll.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -2),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ hub: PlexHub) {
        let same = self.hub?.id == hub.id
        self.hub = hub
        title.text = hub.title
        grid.reloadData()
        if !same { grid.contentOffset = .zero }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        hub?.items.count ?? 0
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "item", for: indexPath)
        if let c = cell as? ItemCell, let h = hub { c.show(h.items[indexPath.item], wide: h.isContinue) }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        if let h = hub, indexPath.item >= h.items.count - 10 { onNearEnd?() }
    }

    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        hub?.isContinue == true ? CGSize(width: 180, height: 142) : CGSize(width: 112, height: 190)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let h = hub, let cell = collectionView.cellForItem(at: indexPath) else { return }
        onPick?(h.items[indexPath.item], cell)
    }
}

/// The big picture at the top of Home.
final class HeroCell: UITableViewCell {
    private let art = ArtView(corner: 14)
    private let title = makeLabel(nil, 26, .heavy, lines: 2)
    private let meta = makeLabel(nil, 13, .regular, UIColor(white: 0.83, alpha: 1))
    private let shade = CAGradientLayer()
    let play = makeButton("Play", icon: Icon.play, background: .white, color: .black)
    let info = makeButton("More info", icon: Icon.info, background: UIColor(white: 1, alpha: 0.2))

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .page
        selectionStyle = .none
        contentView.fill(with: art, inset: UIEdgeInsets(top: 8, left: 16, bottom: 16, right: 16))
        shade.colors = [UIColor.clear.cgColor, UIColor(white: 0.05, alpha: 0.95).cgColor]
        shade.locations = [0.4, 0.95]
        art.layer.addSublayer(shade)
        title.textAlignment = .center
        meta.textAlignment = .center
        play.size(nil, 46)
        info.size(nil, 46)
        let s = stack(.vertical, 10, [title, meta, stack(.horizontal, 10, [play, info], distribute: .fillEqually)])
        s.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(s)
        let width = s.widthAnchor.constraint(equalTo: art.widthAnchor, constant: -32)
        width.priority = UILayoutPriority(900)
        NSLayoutConstraint.activate([
            s.centerXAnchor.constraint(equalTo: art.centerXAnchor),
            s.bottomAnchor.constraint(equalTo: art.bottomAnchor, constant: -16),
            s.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            width,
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = art.bounds
        CATransaction.commit()
    }

    func show(_ item: PlexItem, wide: Bool) {
        if wide { art.show(item.art ?? item.posterPath, 1024, 576) } else { art.show(item.posterPath, 640, 960) }
        title.text = item.displayTitle
        meta.text = item.metaLine
    }
}

final class HomeViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .plain)
    private let chips = UIStackView()
    private let status = StatusView()
    private let banner = makeButton(nil, background: UIColor(red: 0.70, green: 0.03, blue: 0.06, alpha: 1))
    private let observers = Observers()
    private var sections: [PlexSection] = []
    private var selected: String?
    private var hubs: [PlexHub] = []
    private var hero: PlexItem?
    private var loadID = 0
    private var pagers: [String: LibraryPager] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .page
        navigationItem.titleView = makeLabel("PLEXFLIX", 22, .black, .brand)
        navigationItem.rightBarButtonItems = [
            BarButton(image: Icon.server, label: "Servers and profile") { [weak self] in self?.serverMenu() },
        ]

        chips.spacing = 8
        let chipScroll = UIScrollView()
        chipScroll.showsHorizontalScrollIndicator = false
        chipScroll.size(nil, 48)
        chips.translatesAutoresizingMaskIntoConstraints = false
        chipScroll.addSubview(chips)
        NSLayoutConstraint.activate([
            chips.topAnchor.constraint(equalTo: chipScroll.topAnchor, constant: 7),
            chips.bottomAnchor.constraint(equalTo: chipScroll.bottomAnchor, constant: -7),
            chips.leadingAnchor.constraint(equalTo: chipScroll.leadingAnchor, constant: 16),
            chips.trailingAnchor.constraint(equalTo: chipScroll.trailingAnchor, constant: -16),
            chips.heightAnchor.constraint(equalToConstant: 34),
        ])

        table.backgroundColor = .page
        table.separatorStyle = .none
        table.dataSource = self
        table.delegate = self
        table.register(HubCell.self, forCellReuseIdentifier: "hub")
        table.register(HeroCell.self, forCellReuseIdentifier: "hero")
        table.register(WallTitleCell.self, forCellReuseIdentifier: "wallTitle")
        table.register(PosterRowCell.self, forCellReuseIdentifier: "posters")
        table.register(WallEndCell.self, forCellReuseIdentifier: "wallEnd")
        table.estimatedRowHeight = 0   // every height is known, so the list never jumps as a library grows
        table.refreshControl = RefreshControl { [weak self] in
            self?.pagers = [:]
            self?.load()
        }

        banner.layer.cornerRadius = 0
        banner.size(nil, 44)
        banner.onTap = { [weak self] in self?.tabBarController?.selectedIndex = 4 }
        view.fill(with: stack(.vertical, 0, [banner, chipScroll, table]), safeArea: true)
        view.fill(with: status, inset: UIEdgeInsets(top: 48, left: 0, bottom: 0, right: 0), safeArea: true)

        observers.on(.serverChanged) { [weak self] in
            self?.sections = []
            self?.selected = nil
            self?.pagers = [:]
            self?.hubs = []
            self?.hero = nil
            self?.table.reloadData()
            self?.load()
        }
        observers.on(.watchStateChanged) { [weak self] in self?.load() }
        observers.on(.updateFound) { [weak self] in self?.showBanner() }
        showBanner()
        load()
        App.shared.loadServers()
    }

    private func showBanner() {
        let u = App.shared.update
        banner.isHidden = u == nil
        if let u = u { banner.setTitle("PlexFlix build \(u.build) is available ›", for: .normal) }
    }

    private func load() {
        guard let api = App.shared.api else { return }
        loadID += 1
        let id = loadID
        if hubs.isEmpty { status.loading() }
        if sections.isEmpty {
            api.sections { [weak self] result in
                guard let self = self, let s = result.value, App.shared.server == api.conn else { return }
                self.sections = s
                self.showChips()
                if !self.hubs.isEmpty { self.table.reloadData() }
            }
        }
        showChips()
        api.homeHubs(section: selected) { [weak self] result in
            guard let self = self, id == self.loadID else { return }
            self.table.refreshControl?.endRefreshing()
            switch result {
            case .success(let h):
                self.hubs = h
                let pool = h.filter { !$0.isContinue }.flatMap { $0.items }
                self.hero = pool.first { $0.type == "movie" || $0.type == "show" } ?? pool.first
                if h.isEmpty { self.status.message("Nothing here yet.") } else { self.status.clear() }
            case .failure(let e):
                if !self.hubs.isEmpty { return self.alert(e.localizedDescription) }
                self.status.message(e.localizedDescription) { [weak self] in
                    self?.status.loading()
                    App.shared.reconnect { _ in self?.load() }
                }
            }
            self.table.reloadData()
        }
    }

    private func showChips() {
        chips.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let all: [(String, String?)] = [("All", nil)] + sections.map { ($0.title, $0.key) }
        for (title, key) in all {
            let on = key == selected
            let b = makeButton(title, background: on ? .white : .clear, color: on ? .black : .white) { [weak self] in
                guard let self = self, self.selected != key else { return }
                self.selected = key
                self.pagers = [:]
                self.hubs = []
                self.hero = nil
                self.table.reloadData()
                self.load()
            }
            b.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            b.layer.cornerRadius = 17
            b.layer.borderWidth = on ? 0 : 1
            b.layer.borderColor = UIColor(white: 0.3, alpha: 1).cgColor
            chips.addArrangedSubview(b)
        }
    }

    private func serverMenu() {
        var c = App.shared.servers.map { s in
            Choice(title: s.name, checked: s.clientIdentifier == App.shared.server?.machineID) { [weak self] in
                App.shared.use(s) { if case .failure(let e) = $0 { self?.alert(e.localizedDescription) } }
            }
        }
        c.append(Choice(title: "Switch profile") { App.shared.switchProfile() })
        menu("Servers", from: navigationController?.navigationBar ?? view, c)
    }

    // MARK: Whole libraries, below the usual rows

    private func pager(_ s: PlexSection) -> LibraryPager {
        if let p = pagers[s.key] { return p }
        let p = LibraryPager(section: s)
        p.onChange = { [weak self, weak p] in if let p = p { self?.libraryChanged(p) } }
        pagers[s.key] = p
        return p
    }

    /// On All: every library, one row each.
    private var shelves: [PlexSection] {
        selected == nil && !hubs.isEmpty ? sections.filter { !pager($0).isEmpty } : []
    }

    /// On one category: that library, as a wall of posters.
    private var wall: LibraryPager? {
        guard !hubs.isEmpty, let s = sections.first(where: { $0.key == selected }) else { return nil }
        let p = pager(s)
        return p.isEmpty ? nil : p
    }

    private var columns: Int { PosterRowCell.columns(table.bounds.width) }
    private func wallRows(_ p: LibraryPager) -> Int { (p.items.count + columns - 1) / columns }

    private func libraryChanged(_ p: LibraryPager) {
        guard pagers[p.section.key] === p else { return }
        if selected == nil, !p.isEmpty {
            // Just this row, so the others keep their place.
            guard let i = shelves.firstIndex(where: { $0.key == p.section.key }),
                  let cell = table.cellForRow(at: IndexPath(row: i, section: 2)) as? HubCell else { return }
            cell.show(hub(for: p))
        } else {
            table.reloadData()
        }
    }

    private func hub(for p: LibraryPager) -> PlexHub {
        PlexHub(hubIdentifier: "library.\(p.section.key)", title: "All \(p.section.title)", type: p.section.type, items: p.items)
    }

    private func openLibrary(_ s: PlexSection) {
        navigationController?.pushViewController(LibraryViewController(section: s), animated: true)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.table.reloadData() }   // another number of columns
    }

    private func wallCell(_ tableView: UITableView, _ indexPath: IndexPath, _ p: LibraryPager) -> UITableViewCell {
        let rows = wallRows(p)
        if indexPath.row == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "wallTitle", for: indexPath)
            if let c = cell as? WallTitleCell {
                c.show(p.section)
                c.link.onTap = { [weak self] in self?.openLibrary(p.section) }
            }
            return cell
        }
        if indexPath.row > rows {
            let cell = tableView.dequeueReusableCell(withIdentifier: "wallEnd", for: indexPath)
            (cell as? WallEndCell)?.show(failed: p.failed) { [weak self] in
                p.more()
                self?.table.reloadData()
            }
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: "posters", for: indexPath)
        let n = columns, first = (indexPath.row - 1) * n
        (cell as? PosterRowCell)?.show(Array(p.items[first..<min(first + n, p.items.count)]), columns: n) { [weak self] in
            self?.openDetail($0.detailKey)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        if indexPath.section == 2 {
            let p = pager(shelves[indexPath.row])
            if p.items.isEmpty { p.more() }
        } else if indexPath.section == 3, let p = wall, !p.failed, indexPath.row >= wallRows(p) - 3 {
            p.more()
        }
    }

    // MARK: Table

    /// The big picture, the usual rows, then every library (on All) or the chosen one.
    func numberOfSections(in tableView: UITableView) -> Int { 4 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return hero == nil ? 0 : 1
        case 1: return hubs.count
        case 2: return shelves.count
        default: return wall.map { 1 + wallRows($0) + ($0.done ? 0 : 1) } ?? 0
        }
    }

    private var wideHero: Bool { view.bounds.width > 500 }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if indexPath.section == 1 { return HubCell.height(for: hubs[indexPath.row]) }
        if indexPath.section == 2 { return 236 }
        if indexPath.section == 3 {
            if indexPath.row == 0 { return 44 }
            return indexPath.row > (wall.map(wallRows) ?? 0) ? 130 : PosterRowCell.height(table.bounds.width)
        }
        return wideHero ? 420 : 400
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "hero", for: indexPath)
            if let c = cell as? HeroCell, let item = hero {
                c.show(item, wide: wideHero)
                c.play.onTap = { [weak self] in if let self = self { App.shared.play(item, from: self) } }
                c.info.onTap = { [weak self] in self?.openDetail(item.detailKey) }
            }
            return cell
        }
        if indexPath.section == 3, let p = wall { return wallCell(tableView, indexPath, p) }
        let cell = tableView.dequeueReusableCell(withIdentifier: "hub", for: indexPath)
        if indexPath.section == 2, let c = cell as? HubCell {
            let p = pager(shelves[indexPath.row])
            c.onSeeAll = { [weak self] in self?.openLibrary(p.section) }
            c.onNearEnd = { p.more() }
            c.onPick = { [weak self] item, _ in self?.openDetail(item.detailKey) }
            c.show(hub(for: p))
        } else if let c = cell as? HubCell {
            let hub = hubs[indexPath.row]
            c.onSeeAll = nil
            c.onNearEnd = nil
            c.show(hub)
            c.onPick = { [weak self] item, source in
                guard let self = self else { return }
                guard hub.isContinue else { return self.openDetail(item.detailKey) }
                self.menu(item.displayTitle, from: source, [
                    Choice(title: "Resume") { App.shared.play(item, from: self) },
                    Choice(title: "Play from beginning") { App.shared.play(item, fromStart: true, from: self) },
                    Choice(title: "Details") { self.openDetail(item.detailKey) },
                ])
            }
        }
        return cell
    }
}
