import UIKit

enum Theme {
    static let accent = UIColor(red: 0.37, green: 0.88, blue: 1.0, alpha: 1)
    static let glass = UIColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 0.84)
    static let line = UIColor.white.withAlphaComponent(0.14)
    static let ink = UIColor(red: 0.96, green: 0.97, blue: 1.0, alpha: 1)
    static let dim = UIColor(red: 0.80, green: 0.84, blue: 0.92, alpha: 1)
}

enum ButtonStyle { case glass, accent, plain }

/// Buttons are UIControls wired to .touchUpInside so hand input can trigger them with sendActions.
func makeButton(_ title: String? = nil, symbol: String? = nil, style: ButtonStyle = .glass,
                fontSize: CGFloat = 20, action: @escaping () -> Void) -> UIButton {
    var cfg: UIButton.Configuration
    switch style {
    case .accent: cfg = .filled(); cfg.baseBackgroundColor = Theme.accent; cfg.baseForegroundColor = UIColor(white: 0, alpha: 0.9)
    case .glass: cfg = .filled(); cfg.baseBackgroundColor = UIColor.white.withAlphaComponent(0.12); cfg.baseForegroundColor = Theme.ink
    case .plain: cfg = .plain(); cfg.baseForegroundColor = Theme.ink
    }
    cfg.cornerStyle = .capsule
    cfg.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 18, bottom: 12, trailing: 18)
    if let title {
        var t = AttributedString(title)
        t.font = .systemFont(ofSize: fontSize, weight: .semibold)
        cfg.attributedTitle = t
    }
    if let symbol {
        cfg.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: fontSize, weight: .semibold))
        cfg.imagePadding = 8
    }
    let b = UIButton(configuration: cfg)
    b.addAction(UIAction { _ in action() }, for: .touchUpInside)
    return b
}

func makeLabel(_ text: String = "", size: CGFloat, weight: UIFont.Weight = .regular, color: UIColor = Theme.ink) -> UILabel {
    let l = UILabel()
    l.text = text
    l.font = .systemFont(ofSize: size, weight: weight)
    l.textColor = color
    l.numberOfLines = 0
    return l
}

func hstack(_ views: [UIView], spacing: CGFloat = 10) -> UIStackView {
    let s = UIStackView(arrangedSubviews: views)
    s.axis = .horizontal; s.spacing = spacing; s.alignment = .center
    return s
}

func vstack(_ views: [UIView], spacing: CGFloat = 10) -> UIStackView {
    let s = UIStackView(arrangedSubviews: views)
    s.axis = .vertical; s.spacing = spacing
    return s
}

extension UIView {
    func pin(to other: UIView, insets: UIEdgeInsets = .zero) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -insets.right),
            topAnchor.constraint(equalTo: other.topAnchor, constant: insets.top),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -insets.bottom),
        ])
    }
}

/// A container that ignores touches on its own empty area so they fall through to views below.
class PassthroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        return v === self ? nil : v
    }
}

/// Presses a control on behalf of a hand or the headset button.
func activate(_ c: UIControl) {
    flash(c)
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
    if let tf = c as? UITextField { tf.becomeFirstResponder(); return }
    c.sendActions(for: .touchUpInside)
}

/// Brief visual feedback when a control is triggered by a hand.
func flash(_ v: UIView) {
    UIView.animate(withDuration: 0.08, animations: { v.transform = CGAffineTransform(scaleX: 0.9, y: 0.9); v.alpha = 0.7 }) { _ in
        UIView.animate(withDuration: 0.12) { v.transform = .identity; v.alpha = 1 }
    }
}
