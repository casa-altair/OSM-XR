import UIKit

struct LauncherItem {
    let title: String
    let symbol: String
    let color: UIColor
    let action: () -> Void
}

/// Ring of app icons that pops up around your open palm (or the Apps button).
final class LauncherView: PassthroughView {
    private let radius: CGFloat = 150
    private var buttons: [UIView] = []
    private(set) var isOpen = false
    private var hideTimer: Timer?

    func setItems(_ items: [LauncherItem]) {
        buttons.forEach { $0.removeFromSuperview() }
        buttons = []
        let n = items.count
        for (i, item) in items.enumerated() {
            let a = -CGFloat.pi / 2 + CGFloat(i) * 2 * .pi / CGFloat(n)
            buttons.append(makeIcon(item, center: CGPoint(x: cos(a) * radius, y: sin(a) * radius)))
        }
        let close = LauncherItem(title: "Close", symbol: "xmark", color: UIColor(white: 0, alpha: 0.6)) { [weak self] in self?.hide() }
        buttons.append(makeIcon(close, center: .zero, size: 54))
        buttons.forEach { addSubview($0) }
        isHidden = true
    }

    private func makeIcon(_ item: LauncherItem, center: CGPoint, size: CGFloat = 64) -> UIView {
        var cfg = UIButton.Configuration.filled()
        cfg.baseBackgroundColor = item.color
        cfg.baseForegroundColor = .white
        cfg.cornerStyle = .capsule
        cfg.image = UIImage(systemName: item.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size * 0.38, weight: .bold))
        let b = UIButton(configuration: cfg)
        b.addAction(UIAction { [weak self] _ in
            item.action()
            if item.title != "Close" { self?.hide() }
        }, for: .touchUpInside)
        b.frame = CGRect(x: -size / 2, y: -size / 2, width: size, height: size)
        b.layer.borderWidth = 2
        b.layer.borderColor = UIColor.white.withAlphaComponent(0.35).cgColor
        b.layer.cornerRadius = size / 2
        b.layer.shadowOpacity = 0.4; b.layer.shadowRadius = 10; b.layer.shadowOffset = CGSize(width: 0, height: 6)

        let label = makeLabel(item.title, size: 13, weight: .bold)
        label.textAlignment = .center
        label.shadowColor = .black; label.shadowOffset = CGSize(width: 0, height: 1)
        label.frame = CGRect(x: -50, y: size / 2 + 2, width: 100, height: 18)

        let holder = IconHolder(frame: .zero)
        holder.addSubview(b); holder.addSubview(label)
        holder.center = center
        return holder
    }

    func show(at p: CGPoint, in bounds: CGRect) {
        let m = radius + 50
        let c = CGPoint(x: min(max(p.x, m), bounds.width - m), y: min(max(p.y, m + 40), bounds.height - m - 80))
        frame = CGRect(origin: c, size: .zero)
        isHidden = false
        isOpen = true
        for (i, v) in buttons.enumerated() {
            v.transform = CGAffineTransform(scaleX: 0.1, y: 0.1); v.alpha = 0
            UIView.animate(withDuration: 0.35, delay: Double(i) * 0.015, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.8) {
                v.transform = .identity; v.alpha = 1
            }
        }
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in self?.hide() }
    }

    func hide() {
        guard isOpen else { return }
        isOpen = false
        hideTimer?.invalidate()
        UIView.animate(withDuration: 0.15, animations: { self.buttons.forEach { $0.alpha = 0 } }) { _ in
            if !self.isOpen { self.isHidden = true }
        }
    }

    /// A zero-size view clips nothing by default but hit-testing needs to reach the children outside its bounds.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard isOpen else { return false }
        return subviews.contains { $0.point(inside: convert(point, to: $0), with: event) }
    }
}

/// Zero-size holder that accepts points landing on its children.
private final class IconHolder: PassthroughView {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        subviews.contains { !$0.isHidden && $0.alpha > 0.01 && $0.point(inside: convert(point, to: $0), with: event) }
    }
}
