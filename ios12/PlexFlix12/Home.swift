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

/// One titled row that scrolls sideways.
final class HubCell: UITableViewCell, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let title = makeLabel(nil, 18, .bold)
    private let grid: UICollectionView
    private var hub: PlexHub?
    var onPick: ((PlexItem, UIView) -> Void)?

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
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 4),
            title.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            title.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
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
        table.refreshControl = RefreshControl { [weak self] in self?.load() }

        banner.layer.cornerRadius = 0
        banner.size(nil, 44)
        banner.onTap = { [weak self] in self?.tabBarController?.selectedIndex = 4 }
        view.fill(with: stack(.vertical, 0, [banner, chipScroll, table]), safeArea: true)
        view.fill(with: status, inset: UIEdgeInsets(top: 48, left: 0, bottom: 0, right: 0), safeArea: true)

        observers.on(.serverChanged) { [weak self] in
            self?.sections = []
            self?.selected = nil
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

    // MARK: Table

    func numberOfSections(in tableView: UITableView) -> Int { 2 }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? (hero == nil ? 0 : 1) : hubs.count
    }

    private var wideHero: Bool { view.bounds.width > 500 }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        if indexPath.section == 1 { return HubCell.height(for: hubs[indexPath.row]) }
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
        let cell = tableView.dequeueReusableCell(withIdentifier: "hub", for: indexPath)
        if let c = cell as? HubCell {
            let hub = hubs[indexPath.row]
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
