import UIKit

final class SignInViewController: UIViewController {
    private let codeLabel = makeLabel(nil, 44, .heavy)
    private let hint = makeLabel("Your Plex libraries, Netflix-style.", 16, .regular, .dim, lines: 0)
    private let button = makeButton("Sign in with Plex", background: .brand)
    private let open = makeButton("Open plex.tv/link on this device")
    private var pin: PlexPin?
    private var timer: Timer?
    private var started = Date()
    private var checking = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .page
        hint.textAlignment = .center
        codeLabel.isHidden = true
        open.isHidden = true
        button.size(300, 50)
        open.size(300, 50)
        button.onTap = { [weak self] in self?.start() }
        open.onTap = { if let u = URL(string: "https://plex.tv/link") { UIApplication.shared.open(u) } }
        let s = stack(.vertical, 20, [makeLabel("PLEXFLIX", 44, .heavy, .brand), hint, codeLabel, button, open], align: .center)
        view.center(s)
        hint.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48).isActive = true
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        timer?.invalidate()
    }

    private func start() {
        timer?.invalidate()
        button.isEnabled = false
        hint.text = "Getting a code…"
        PlexTV.createPin { [weak self] result in
            guard let self = self else { return }
            self.button.isEnabled = true
            switch result {
            case .failure(let e):
                self.reset(e.localizedDescription)
            case .success(let p):
                self.pin = p
                self.started = Date()
                self.codeLabel.text = p.code.uppercased()
                self.codeLabel.isHidden = false
                self.open.isHidden = false
                self.button.setTitle("Get a new code", for: .normal)
                self.hint.text = "On any phone or computer, go to plex.tv/link and enter this code. This screen moves on by itself."
                self.timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.check() }
            }
        }
    }

    private func check() {
        guard let p = pin, !checking else { return }
        if Date().timeIntervalSince(started) > 14 * 60 { return reset("That code expired. Get a new one.") }
        checking = true
        PlexTV.checkPin(p.id) { [weak self] result in
            guard let self = self else { return }
            self.checking = false
            guard self.pin?.id == p.id else { return }
            // Other failures are usually a brief network drop, so keep waiting.
            if case .failure(PlexError.http(404)) = result { return self.reset("That code expired. Get a new one.") }
            if let token = result.value?.authToken, !token.isEmpty {
                self.timer?.invalidate()
                App.shared.signedIn(token: token)
            }
        }
    }

    private func reset(_ message: String) {
        timer?.invalidate()
        pin = nil
        codeLabel.isHidden = true
        open.isHidden = true
        button.setTitle("Sign in with Plex", for: .normal)
        hint.text = message
    }
}

final class ProfilesViewController: UIViewController {
    private let list = UIStackView()
    private let status = StatusView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .page
        list.axis = .vertical
        list.spacing = 12

        let signOut = makeButton("Sign out", background: .clear, color: .dim) { App.shared.signOut() }
        signOut.size(nil, 44)
        let column = stack(.vertical, 24, [makeLabel("PLEXFLIX", 22, .heavy, .brand), makeLabel("Who's watching?", 24, .bold), list, signOut],
                           align: .center)
        let scroll = UIScrollView()
        view.fill(with: scroll, safeArea: true)
        column.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 32),
            column.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -32),
            column.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            column.widthAnchor.constraint(equalTo: scroll.widthAnchor),
        ])
        status.isUserInteractionEnabled = true
        view.fill(with: status, safeArea: true)
        load()
    }

    private func load() {
        guard let token = App.shared.accountToken else { return }
        status.loading()
        PlexTV.homeUsers(token: token) { [weak self] result in
            guard let self = self else { return }
            if let users = result.value, !users.isEmpty { return self.show(users) }
            // Not part of a Plex Home: use the account itself.
            PlexTV.account(token: token) { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success(let a):
                    self.show([HomeUser(id: a.uuid, uuid: a.uuid, title: a.title ?? a.username ?? "Me",
                                        thumb: a.thumb, protected: false, isAccountFallback: true)])
                case .failure(PlexError.unauthorized):
                    App.shared.signOut()
                case .failure:
                    self.status.message("Couldn't load your Plex account. Check your connection.") { [weak self] in self?.load() }
                }
            }
        }
    }

    private func show(_ users: [HomeUser]) {
        status.clear()
        for u in users {
            let art = ArtView(corner: 8)
            art.size(56, 56)
            art.show(url: u.thumb.flatMap { URL(string: $0) })
            let row = stack(.horizontal, 14, [art, makeLabel(u.title, 18, .semibold)], align: .center)
            if u.protected { row.addArrangedSubview(makeLabel("PIN", 12, .bold, .dim)) }
            row.isUserInteractionEnabled = false
            let b = TapButton(frame: .zero)
            b.backgroundColor = .card
            b.layer.cornerRadius = 10
            b.accessibilityLabel = u.title
            b.onTap = { [weak self] in self?.pick(u) }
            b.fill(with: row, inset: UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 14))
            b.size(300, nil)
            list.addArrangedSubview(b)
        }
    }

    private func pick(_ u: HomeUser) {
        guard u.protected else { return choose(u, pin: nil) }
        let a = UIAlertController(title: u.title, message: "Enter the PIN for this profile.", preferredStyle: .alert)
        a.addTextField {
            $0.isSecureTextEntry = true
            $0.keyboardType = .numberPad
            $0.placeholder = "4-digit PIN"
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Continue", style: .default) { [weak self, weak a] _ in
            self?.choose(u, pin: a?.textFields?.first?.text ?? "")
        })
        present(a, animated: true)
    }

    private func choose(_ u: HomeUser, pin: String?) {
        list.isUserInteractionEnabled = false
        list.alpha = 0.4
        status.loading()
        App.shared.choose(user: u, pin: pin) { [weak self] result in
            guard let self = self else { return }
            self.list.isUserInteractionEnabled = true
            self.list.alpha = 1
            self.status.clear()
            if case .failure(let e) = result { self.alert(e.localizedDescription) }
        }
    }
}
