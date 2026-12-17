import UIKit

/// Floating settings screen. It lives in the world like the other screens so it also works inside the headset.
final class SettingsPanel {
    let panel: SpatialPanel
    var onPickPhoto: (() -> Void)?
    private var refreshers: [() -> Void] = []
    private let s = AppSettings.shared

    init() {
        let chrome = PanelChromeView(title: "Settings", symbol: "gearshape.fill", contentSize: CGSize(width: 760, height: 900))
        panel = SpatialPanel(chrome: chrome, widthMeters: 0.62, distance: 1.15)

        let photo = makeButton("Choose 360° photo…", symbol: "photo", fontSize: 18) { [weak self] in self?.onPickPhoto?() }
        let col = vstack([
            choice("Mode", ["AR · camera", "VR · virtual world"], { self.s.mode == .ar ? 0 : 1 }) { self.s.mode = $0 == 0 ? .ar : .vr },
            choice("VR glasses (side by side)", ["Off", "On"], { self.s.glasses ? 1 : 0 }) { self.s.glasses = $0 == 1 },
            choice("VR world", VRWorld.allCases.map(\.title), { VRWorld.allCases.firstIndex(of: self.s.vrWorld) ?? 0 }) {
                self.s.vrWorld = VRWorld.allCases[$0]
            },
            hstack([UIView(), photo], spacing: 0),
            choice("VR tracking", ["Walk around (camera hidden)", "Head only (camera off)"], { self.s.vrTracking == .walk ? 0 : 1 }) {
                self.s.vrTracking = $0 == 0 ? .walk : .head
            },
            choice("Hand gestures in AR", ["On", "Off"], { self.s.handsOn ? 0 : 1 }) { self.s.handsOn = $0 == 0 },
            choice("Pointer hand", ["Right", "Left"], { self.s.rightHand ? 0 : 1 }) { self.s.rightHand = $0 == 0 },
            header("Glasses fit"),
            stepper("Eye distance", { "\(Int(self.s.eyeDistanceMM.rounded())) mm" }) { self.s.eyeDistanceMM += $0 },
            stepper("Image size", { "\(Int((self.s.imageScale * 100).rounded()))%" }) { self.s.imageScale += $0 * 0.05 },
            stepper("Height", { let v = Int(self.s.verticalOffset); return v == 0 ? "centre" : v < 0 ? "up \(-v)" : "down \(v)" }) {
                self.s.verticalOffset += $0 * 10
            },
            makeLabel("In glasses: press the headset button to click what the centre dot is on. Look down for the menu. "
                      + "Take the phone out and tap with two fingers to leave glasses mode.", size: 16, color: Theme.dim),
        ], spacing: 14)
        chrome.content.addSubview(col)
        col.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            col.leadingAnchor.constraint(equalTo: chrome.content.leadingAnchor, constant: 14),
            col.trailingAnchor.constraint(equalTo: chrome.content.trailingAnchor, constant: -14),
            col.topAnchor.constraint(equalTo: chrome.content.topAnchor, constant: 6),
        ])
        refresh()
    }

    func refresh() { refreshers.forEach { $0() } }

    private func header(_ text: String) -> UILabel {
        makeLabel(text, size: 18, weight: .bold, color: Theme.accent)
    }

    private func choice(_ title: String, _ options: [String], _ selected: @escaping () -> Int, _ pick: @escaping (Int) -> Void) -> UIView {
        var buttons: [UIButton] = []
        for (i, o) in options.enumerated() {
            let b = makeButton(o, fontSize: options.count > 3 ? 16 : 18) { pick(i) }
            b.configuration?.titleLineBreakMode = .byTruncatingTail
            buttons.append(b)
        }
        let row = UIStackView(arrangedSubviews: buttons)
        row.axis = .horizontal
        row.spacing = 8
        row.distribution = .fillEqually
        refreshers.append {
            let sel = selected()
            for (i, b) in buttons.enumerated() {
                let on = i == sel
                b.configuration?.baseBackgroundColor = on ? Theme.accent : UIColor.white.withAlphaComponent(0.12)
                b.configuration?.baseForegroundColor = on ? UIColor(white: 0, alpha: 0.9) : Theme.ink
            }
        }
        return vstack([header(title), row], spacing: 6)
    }

    private func stepper(_ title: String, _ value: @escaping () -> String, _ step: @escaping (Double) -> Void) -> UIView {
        let label = makeLabel(title, size: 19, weight: .semibold)
        let v = makeLabel("", size: 19, weight: .semibold, color: Theme.accent)
        v.textAlignment = .center
        v.widthAnchor.constraint(equalToConstant: 120).isActive = true
        let minus = makeButton(symbol: "minus", fontSize: 18) { step(-1) }
        let plus = makeButton(symbol: "plus", fontSize: 18) { step(1) }
        refreshers.append { v.text = value() }
        return hstack([label, UIView(), minus, v, plus], spacing: 8)
    }
}

/// Grid of apps that stays put in the world, so it can be picked with the centre dot inside the headset.
final class AppsPanel {
    let panel: SpatialPanel

    init(items: [LauncherItem]) {
        let cols = 4
        let cell = CGSize(width: 150, height: 130)
        let rows = (items.count + cols - 1) / cols
        let chrome = PanelChromeView(title: "Apps", symbol: "square.grid.2x2.fill",
                                     contentSize: CGSize(width: CGFloat(cols) * cell.width + 20, height: CGFloat(rows) * cell.height + 20))
        panel = SpatialPanel(chrome: chrome, widthMeters: 0.55, distance: 1.1)
        for (i, item) in items.enumerated() {
            var cfg = UIButton.Configuration.plain()
            cfg.image = UIImage(systemName: item.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .bold))
            cfg.imagePlacement = .top
            cfg.imagePadding = 10
            cfg.baseForegroundColor = .white
            var t = AttributedString(item.title)
            t.font = .systemFont(ofSize: 16, weight: .semibold)
            cfg.attributedTitle = t
            cfg.background.backgroundColor = item.color.withAlphaComponent(0.85)
            cfg.background.cornerRadius = 22
            let b = UIButton(configuration: cfg)
            b.addAction(UIAction { [weak p = panel] _ in
                p?.isOpen = false
                item.action()
            }, for: .touchUpInside)
            b.frame = CGRect(x: 10 + CGFloat(i % cols) * cell.width + 6, y: 10 + CGFloat(i / cols) * cell.height + 6,
                             width: cell.width - 12, height: cell.height - 12)
            chrome.content.addSubview(b)
        }
    }
}
