import UIKit

extension Notification.Name {
    static let phaseChanged = Notification.Name("phaseChanged")
    static let serverChanged = Notification.Name("serverChanged")
    static let watchStateChanged = Notification.Name("watchStateChanged")
    static let downloadsChanged = Notification.Name("downloadsChanged")
    static let updateFound = Notification.Name("updateFound")
}

/// Runs a block for a notification until this object goes away.
final class Observers {
    private var tokens: [NSObjectProtocol] = []

    func on(_ name: Notification.Name, object: Any? = nil, _ f: @escaping () -> Void) {
        tokens.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { _ in f() })
    }

    func removeAll() {
        tokens.forEach { NotificationCenter.default.removeObserver($0) }
        tokens = []
    }

    deinit { removeAll() }
}

extension UIColor {
    static let brand = UIColor(red: 0.90, green: 0.04, blue: 0.08, alpha: 1)
    static let card = UIColor(white: 0.15, alpha: 1)
    static let dim = UIColor(white: 0.60, alpha: 1)
    static let page = UIColor.black
}

// MARK: - Layout helpers

extension UIView {
    /// Adds a subview pinned to every edge.
    func fill(with v: UIView, inset: UIEdgeInsets = .zero, safeArea: Bool = false) {
        v.translatesAutoresizingMaskIntoConstraints = false
        addSubview(v)
        let g = safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: safeArea ? g.topAnchor : topAnchor, constant: inset.top),
            v.leadingAnchor.constraint(equalTo: safeArea ? g.leadingAnchor : leadingAnchor, constant: inset.left),
            v.trailingAnchor.constraint(equalTo: safeArea ? g.trailingAnchor : trailingAnchor, constant: -inset.right),
            v.bottomAnchor.constraint(equalTo: safeArea ? g.bottomAnchor : bottomAnchor, constant: -inset.bottom),
        ])
    }

    func center(_ v: UIView) {
        v.translatesAutoresizingMaskIntoConstraints = false
        addSubview(v)
        NSLayoutConstraint.activate([
            v.centerXAnchor.constraint(equalTo: centerXAnchor),
            v.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @discardableResult
    func size(_ w: CGFloat? = nil, _ h: CGFloat? = nil) -> Self {
        translatesAutoresizingMaskIntoConstraints = false
        // Just below required, so a table row being measured can bend instead of logging a conflict.
        for (anchor, value) in [(widthAnchor, w), (heightAnchor, h)] {
            guard let value = value else { continue }
            let c = anchor.constraint(equalToConstant: value)
            c.priority = UILayoutPriority(999)
            c.isActive = true
        }
        return self
    }
}

func stack(_ axis: NSLayoutConstraint.Axis, _ spacing: CGFloat, _ views: [UIView],
           align: UIStackView.Alignment = .fill, distribute: UIStackView.Distribution = .fill) -> UIStackView {
    let s = UIStackView(arrangedSubviews: views)
    s.axis = axis
    s.spacing = spacing
    s.alignment = align
    s.distribution = distribute
    return s
}

func makeLabel(_ text: String? = nil, _ size: CGFloat = 15, _ weight: UIFont.Weight = .regular,
               _ color: UIColor = .white, lines: Int = 1) -> UILabel {
    let l = UILabel()
    l.text = text
    l.font = .systemFont(ofSize: size, weight: weight)
    l.textColor = color
    l.numberOfLines = lines
    return l
}

func makeButton(_ title: String?, icon: UIImage? = nil, background: UIColor = .card, color: UIColor = .white,
                onTap: (() -> Void)? = nil) -> TapButton {
    let b = TapButton(frame: .zero)
    b.setTitle(title, for: .normal)
    b.setTitleColor(color, for: .normal)
    b.setImage(icon, for: .normal)
    b.tintColor = color
    b.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
    b.titleLabel?.adjustsFontSizeToFitWidth = true
    b.titleLabel?.minimumScaleFactor = 0.7
    if icon != nil && title != nil { b.titleEdgeInsets = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: -8) }
    b.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
    b.backgroundColor = background
    b.layer.cornerRadius = 8
    b.onTap = onTap
    return b
}

func iconButton(_ icon: UIImage, label: String, onTap: (() -> Void)? = nil) -> TapButton {
    let b = TapButton(frame: .zero)
    b.setImage(icon, for: .normal)
    b.tintColor = .white
    b.accessibilityLabel = label
    b.onTap = onTap
    return b.size(44, 44)
}

// MARK: - Icons (iOS 12 has no built-in symbols, so these are drawn here)

enum Icon {
    private static func draw(_ size: CGFloat, _ body: @escaping (CGFloat) -> Void) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { _ in
            UIColor.black.set()
            body(size)
        }.withRenderingMode(.alwaysTemplate)
    }

    /// Strokes lines given in a 24 × 24 grid.
    private static func lines(_ size: CGFloat, width: CGFloat = 2, _ groups: [[(CGFloat, CGFloat)]], closed: Bool = false) {
        let k = size / 24
        for g in groups {
            guard let first = g.first else { continue }
            let p = UIBezierPath()
            p.move(to: CGPoint(x: first.0 * k, y: first.1 * k))
            for pt in g.dropFirst() { p.addLine(to: CGPoint(x: pt.0 * k, y: pt.1 * k)) }
            if closed { p.close() }
            p.lineWidth = width * k
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            p.stroke()
        }
    }

    private static func fillShape(_ size: CGFloat, _ pts: [(CGFloat, CGFloat)]) {
        let k = size / 24
        let p = UIBezierPath()
        p.move(to: CGPoint(x: pts[0].0 * k, y: pts[0].1 * k))
        for pt in pts.dropFirst() { p.addLine(to: CGPoint(x: pt.0 * k, y: pt.1 * k)) }
        p.close()
        p.fill()
    }

    static let home = draw(26) { lines($0, [[(3, 11), (12, 3.5), (21, 11)], [(5.5, 9.5), (5.5, 20.5), (18.5, 20.5), (18.5, 9.5)]]) }
    static let tv = draw(26) { s in
        lines(s, [[(3, 8), (21, 8), (21, 20), (3, 20)]], closed: true)
        lines(s, [[(8, 3), (12, 8), (16, 3)]])
    }
    static let search = draw(26) { s in
        let k = s / 24
        let c = UIBezierPath(ovalIn: CGRect(x: 4 * k, y: 4 * k, width: 12 * k, height: 12 * k))
        c.lineWidth = 2 * k
        c.stroke()
        lines(s, [[(14.5, 14.5), (20.5, 20.5)]])
    }
    static let download = draw(26) { lines($0, [[(12, 3), (12, 15)], [(7, 10.5), (12, 15.5), (17, 10.5)], [(4, 20.5), (20, 20.5)]]) }
    static let menu = draw(26) { lines($0, [[(4, 6), (20, 6)], [(4, 12), (20, 12)], [(4, 18), (20, 18)]]) }
    static let close = draw(24) { lines($0, [[(5, 5), (19, 19)], [(19, 5), (5, 19)]]) }
    static let check = draw(22) { lines($0, width: 2.6, [[(4, 12.5), (9.5, 18), (20, 6.5)]]) }
    static let stop = draw(22) { fillShape($0, [(6, 6), (18, 6), (18, 18), (6, 18)]) }
    static let play = play(20)
    static let bigPlay = play(44)
    static let bigPause = draw(44) { s in
        fillShape(s, [(5.5, 4), (10, 4), (10, 20), (5.5, 20)])
        fillShape(s, [(14, 4), (18.5, 4), (18.5, 20), (14, 20)])
    }
    static let rotate = draw(24) { s in
        lines(s, [[(4, 7), (20, 7), (20, 17), (4, 17)]], closed: true)
        lines(s, width: 1.6, [[(9, 20.5), (15, 20.5)], [(9, 3.5), (15, 3.5)]])
    }
    static let miniPlayer = draw(24) { s in
        lines(s, [[(3, 5), (21, 5), (21, 19), (3, 19)]], closed: true)
        fillShape(s, [(12, 12), (19, 12), (19, 17), (12, 17)])
    }
    static let info = draw(24) { s in
        let k = s / 24
        let c = UIBezierPath(ovalIn: CGRect(x: 3 * k, y: 3 * k, width: 18 * k, height: 18 * k))
        c.lineWidth = 1.8 * k
        c.stroke()
        lines(s, [[(12, 11), (12, 16.5)], [(12, 7.5), (12, 7.6)]])
    }
    static let lock = draw(24) { s in
        fillShape(s, [(5, 10.5), (19, 10.5), (19, 21), (5, 21)])
        lines(s, [[(8, 10.5), (8, 7), (9.5, 4.3), (12, 3.3), (14.5, 4.3), (16, 7), (16, 10.5)]])
    }
    static let star = draw(24) { lines($0, width: 1.8, [starPoints], closed: true) }
    static let starFilled = draw(24) { fillShape($0, starPoints) }
    private static let starPoints: [(CGFloat, CGFloat)] = (0..<10).map { i in
        let r: CGFloat = i % 2 == 0 ? 9.5 : 4, a = CGFloat(i) * .pi / 5 - .pi / 2
        return (12 + r * cos(a), 12.5 + r * sin(a))
    }
    static let server = draw(24) { s in
        lines(s, [[(4, 4), (20, 4), (20, 10.5), (4, 10.5)], [(4, 13.5), (20, 13.5), (20, 20), (4, 20)]], closed: true)
        lines(s, [[(7.5, 7.2), (7.6, 7.2)], [(7.5, 16.8), (7.6, 16.8)]])
    }

    private static func play(_ size: CGFloat) -> UIImage {
        draw(size) { fillShape($0, [(6, 3.5), (20.5, 12), (6, 20.5)]) }
    }
}

// MARK: - Images

/// A Plex artwork image, resized by the server and cached.
final class ArtView: UIImageView {
    private static let cache: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.totalCostLimit = 40 * 1024 * 1024   // these devices have about 1 GB of memory
        return c
    }()

    private var task: URLSessionDataTask?
    private var current: URL?

    init(corner: CGFloat = 0) {
        super.init(frame: .zero)
        contentMode = .scaleAspectFill
        clipsToBounds = true
        backgroundColor = .card
        layer.cornerRadius = corner
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit { task?.cancel() }

    func show(_ path: String?, _ width: Int, _ height: Int) {
        show(url: App.shared.api?.imageURL(path, width: width, height: height))
    }

    func show(url: URL?) {
        if url == current && image != nil { return }
        task?.cancel()
        current = url
        image = nil
        guard let url = url else { return }
        if let hit = Self.cache.object(forKey: url as NSURL) {
            image = hit
            return
        }
        task = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let img = UIImage(data: data) else { return }
            let cost = Int(img.size.width * img.size.height * img.scale * img.scale) * 4
            Self.cache.setObject(img, forKey: url as NSURL, cost: cost)
            DispatchQueue.main.async {
                if self?.current == url { self?.image = img }
            }
        }
        task?.resume()
    }
}

/// The thin red "watched so far" line.
final class ProgressLine: UIView {
    private let bar = UIView()

    var fraction: Double? {
        didSet {
            isHidden = fraction == nil
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 1, alpha: 0.25)
        bar.backgroundColor = .brand
        addSubview(bar)
        isHidden = true
        size(nil, 3)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let f = CGFloat(min(max(fraction ?? 0, 0), 1))
        bar.frame = CGRect(x: 0, y: 0, width: bounds.width * f, height: bounds.height)
    }

    /// Puts the line along the bottom of a picture.
    func attach(to v: UIView) {
        translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(self)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: v.leadingAnchor),
            trailingAnchor.constraint(equalTo: v.trailingAnchor),
            bottomAnchor.constraint(equalTo: v.bottomAnchor),
        ])
    }
}

// MARK: - Loading / empty / error message shown behind a list

final class StatusView: UIView {
    private let spinner = UIActivityIndicatorView(style: .whiteLarge)
    private let label = makeLabel(nil, 15, .regular, .dim, lines: 0)
    private let retry = makeButton("Try again")

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.textAlignment = .center
        retry.size(nil, 44)
        let s = stack(.vertical, 16, [spinner, label, retry], align: .center)
        center(s)
        label.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -48).isActive = true
        clear()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func clear() {
        spinner.stopAnimating()
        isHidden = true
    }

    func loading() {
        isHidden = false
        label.isHidden = true
        retry.isHidden = true
        spinner.startAnimating()
    }

    func message(_ text: String, onRetry: (() -> Void)? = nil) {
        isHidden = false
        spinner.stopAnimating()
        label.isHidden = false
        label.text = text
        retry.isHidden = onRetry == nil
        retry.onTap = onRetry
    }
}

// MARK: - Alerts and menus

struct Choice {
    let title: String
    var checked = false
    var destructive = false
    let action: () -> Void
}

extension UIViewController {
    func alert(_ message: String, title: String? = nil) {
        let a = UIAlertController(title: title, message: message, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        (presentedViewController ?? self).present(a, animated: true)
    }

    /// A menu from the bottom on iPhone, or a pop-over from `source` on iPad.
    func menu(_ title: String?, from source: UIView, _ choices: [Choice]) {
        let a = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
        for c in choices {
            a.addAction(UIAlertAction(title: (c.checked ? "✓ " : "") + c.title,
                                      style: c.destructive ? .destructive : .default) { _ in c.action() })
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.popoverPresentationController?.sourceView = source
        a.popoverPresentationController?.sourceRect = source.bounds
        present(a, animated: true)
    }

    func openDetail(_ ratingKey: String) {
        navigationController?.pushViewController(DetailViewController(ratingKey: ratingKey), animated: true)
    }
}
