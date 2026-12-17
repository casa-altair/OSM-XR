import UIKit

/// Frame around every floating screen: a title bar you grab to move it, size and close buttons, and a content area.
final class PanelChromeView: UIView {
    static let headerHeight: CGFloat = 64
    static let padding: CGFloat = 14

    let content = UIView()
    let header = UIView()
    private let titleLabel: UILabel
    var onClose: (() -> Void)?
    var onResize: ((Float) -> Void)?

    init(title: String, symbol: String, contentSize: CGSize) {
        titleLabel = makeLabel(title, size: 24, weight: .bold)
        let p = Self.padding
        let size = CGSize(width: contentSize.width + p * 2, height: contentSize.height + Self.headerHeight + p)
        super.init(frame: CGRect(origin: .zero, size: size))
        bounds = CGRect(origin: .zero, size: size)
        backgroundColor = Theme.glass
        layer.cornerRadius = 30
        layer.borderWidth = 1
        layer.borderColor = Theme.line.cgColor
        layer.allowsEdgeAntialiasing = true

        addSubview(header)
        header.frame = CGRect(x: 0, y: 0, width: size.width, height: Self.headerHeight)
        let icon = UIImageView(image: UIImage(systemName: symbol))
        icon.tintColor = Theme.accent
        icon.preferredSymbolConfiguration = .init(pointSize: 22, weight: .semibold)
        let grip = UIView()
        grip.backgroundColor = UIColor.white.withAlphaComponent(0.35)
        grip.layer.cornerRadius = 4
        grip.translatesAutoresizingMaskIntoConstraints = false
        grip.widthAnchor.constraint(equalToConstant: 90).isActive = true
        grip.heightAnchor.constraint(equalToConstant: 8).isActive = true

        let minus = makeButton(symbol: "minus", fontSize: 18) { [weak self] in self?.onResize?(0.85) }
        let plus = makeButton(symbol: "plus", fontSize: 18) { [weak self] in self?.onResize?(1.18) }
        let close = makeButton(symbol: "xmark", fontSize: 18) { [weak self] in self?.onClose?() }
        let left = hstack([icon, titleLabel], spacing: 10)
        let right = hstack([minus, plus, close], spacing: 8)
        for v in [left, grip, right] { v.translatesAutoresizingMaskIntoConstraints = false; header.addSubview(v) }
        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 20),
            left.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            grip.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            grip.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            right.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12),
            right.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])

        addSubview(content)
        content.frame = CGRect(x: p, y: Self.headerHeight, width: contentSize.width, height: contentSize.height)
        content.layer.cornerRadius = 18
        content.clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func setTitle(_ t: String) { titleLabel.text = t }

    var isHeld = false {
        didSet { layer.borderColor = (isHeld ? Theme.accent : Theme.line).cgColor; layer.borderWidth = isHeld ? 3 : 1 }
    }
}
