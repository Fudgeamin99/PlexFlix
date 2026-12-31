import UIKit

// UIKit controls that call a closure instead of a target/selector.

class TapButton: UIButton {
    var onTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addTarget(self, action: #selector(fire), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.5 : 1 } }

    @objc private func fire() { onTap?() }
}

final class BarButton: UIBarButtonItem {
    private var onTap: (() -> Void)?

    convenience init(image: UIImage, label: String, onTap: @escaping () -> Void) {
        self.init(image: image, style: .plain, target: nil, action: nil)
        accessibilityLabel = label
        hook(onTap)
    }

    convenience init(title: String, onTap: @escaping () -> Void) {
        self.init(title: title, style: .plain, target: nil, action: nil)
        hook(onTap)
    }

    private func hook(_ f: @escaping () -> Void) {
        onTap = f
        target = self
        action = #selector(fire)
    }

    @objc private func fire() { onTap?() }
}

final class TapGesture: UITapGestureRecognizer {
    private var onTap: ((UITapGestureRecognizer) -> Void)?

    convenience init(taps: Int = 1, onTap: @escaping (UITapGestureRecognizer) -> Void) {
        self.init(target: nil, action: nil)
        numberOfTapsRequired = taps
        self.onTap = onTap
        addTarget(self, action: #selector(fire))
    }

    @objc private func fire() { onTap?(self) }
}

final class PanGesture: UIPanGestureRecognizer {
    private var onPan: ((UIPanGestureRecognizer) -> Void)?

    convenience init(onPan: @escaping (UIPanGestureRecognizer) -> Void) {
        self.init(target: nil, action: nil)
        self.onPan = onPan
        addTarget(self, action: #selector(fire))
    }

    @objc private func fire() { onPan?(self) }
}

final class PinchGesture: UIPinchGestureRecognizer {
    private var onPinch: ((UIPinchGestureRecognizer) -> Void)?

    convenience init(onPinch: @escaping (UIPinchGestureRecognizer) -> Void) {
        self.init(target: nil, action: nil)
        self.onPinch = onPinch
        addTarget(self, action: #selector(fire))
    }

    @objc private func fire() { onPinch?(self) }
}

final class RefreshControl: UIRefreshControl {
    var onRefresh: (() -> Void)?

    convenience init(onRefresh: @escaping () -> Void) {
        self.init()
        self.onRefresh = onRefresh
        tintColor = .white
        addTarget(self, action: #selector(fire), for: .valueChanged)
    }

    @objc private func fire() { onRefresh?() }
}

final class ScrubSlider: UISlider {
    /// (value, still dragging)
    var onScrub: ((Float, Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addTarget(self, action: #selector(moved), for: .valueChanged)
        addTarget(self, action: #selector(released), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Keeps the screen's own drag and tap gestures from interrupting a drag along the timeline.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer is PanGesture || gestureRecognizer is TapGesture { return false }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    @objc private func moved() { onScrub?(value, true) }
    @objc private func released() { onScrub?(value, false) }
}
