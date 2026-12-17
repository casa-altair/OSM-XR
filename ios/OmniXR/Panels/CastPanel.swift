import UIKit

/// Floating screen showing a Mac's display, with remote mouse and keyboard.
/// Pairing happens once on a hand-friendly keypad; after that the Mac reconnects automatically.
final class CastPanel {
    let panel: SpatialPanel
    let client = CastClient()
    private let pairing = UIView()
    private let macRow = UIStackView()
    private let pinLabel = makeLabel("", size: 40, weight: .bold, color: Theme.accent)
    private let status = makeLabel("Open \(Brand.cast) on your Mac", size: 17, color: Theme.dim)
    private let keyBar = UIView()
    private let keyInput = KeyCaptureView()
    private var muteButton: UIButton!
    private var controlButton: UIButton!
    private var modifierButtons: [String: UIButton] = [:]
    private var modifiers = Set<String>()
    private var pin = ""
    private var selectedMac: MacInfo?
    var onToast: ((String) -> Void)?

    init() {
        let videoSize = CGSize(width: 960, height: 540)
        let chrome = PanelChromeView(title: "Mac Cast", symbol: "macbook", contentSize: CGSize(width: videoSize.width, height: videoSize.height + 70))
        panel = SpatialPanel(chrome: chrome, widthMeters: 1.25, distance: 1.7)

        let video = client.video
        video.frame = CGRect(origin: .zero, size: videoSize)
        video.layer.cornerRadius = 16
        video.clipsToBounds = true
        chrome.content.addSubview(video)
        video.onInput = { [weak self] e in self?.client.send(e) }

        buildKeyBar(width: videoSize.width, bottom: videoSize.height)
        chrome.content.addSubview(keyBar)
        chrome.content.addSubview(keyInput)
        keyInput.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        keyInput.onText = { [weak self] t in self?.typed(t) }
        keyInput.onBackspace = { [weak self] in self?.sendKey(MacKey.delete) }

        pairing.frame = video.frame
        pairing.backgroundColor = UIColor(white: 0.04, alpha: 0.94)
        pairing.layer.cornerRadius = 16
        chrome.content.addSubview(pairing)
        buildPairing()

        controlButton = makeButton("Control", symbol: "cursorarrow.click", style: .accent, fontSize: 16) { [weak self] in self?.toggleControl() }
        let keys = makeButton("Keys", symbol: "keyboard", fontSize: 16) { [weak self] in self?.toggleKeyboard() }
        muteButton = makeButton("Sound", symbol: "speaker.wave.2.fill", fontSize: 16) { [weak self] in self?.toggleMute() }
        let pairB = makeButton("Macs", symbol: "link", fontSize: 16) { [weak self] in self?.showPairing(true) }
        let stopB = makeButton(symbol: "xmark.circle", fontSize: 16) { [weak self] in
            self?.client.disconnect(userInitiated: true); self?.showPairing(true)
        }
        status.numberOfLines = 2
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let bar = hstack([status, UIView(), controlButton, keys, muteButton, pairB, stopB], spacing: 8)
        bar.frame = CGRect(x: 4, y: videoSize.height + 10, width: videoSize.width - 8, height: 56)
        chrome.content.addSubview(bar)

        client.onMacsChanged = { [weak self] _ in self?.rebuildMacs() }
        client.onState = { [weak self] s in self?.apply(s) }
    }

    /// Called when the panel opens: starts searching and reconnects to a paired Mac on its own.
    func activate() {
        client.autoConnectPaused = false
        client.startBrowsing()
        client.autoConnectIfPossible()
    }

    // MARK: pairing

    private func buildPairing() {
        let title = makeLabel("Your Macs", size: 22, weight: .bold)
        macRow.axis = .horizontal; macRow.spacing = 10
        let title2 = makeLabel("New Mac? Pick it, then type the 6-digit code shown in \(Brand.cast) (only once)", size: 19, weight: .semibold, color: Theme.dim)
        pinLabel.text = "_ _ _ _ _ _"
        let digits = hstack((1...9).map(String.init).appending("0").map { d in
            let b = makeButton(d, fontSize: 26) { [weak self] in self?.typePin(d) }
            b.widthAnchor.constraint(equalToConstant: 68).isActive = true
            return b
        }, spacing: 8)
        let back = makeButton(symbol: "delete.left", fontSize: 22) { [weak self] in self?.backspacePin() }
        let go = makeButton("Pair", style: .accent, fontSize: 22) { [weak self] in self?.pairSelected() }
        let forget = makeButton("Forget paired Macs", symbol: "trash", fontSize: 17) { [weak self] in
            self?.client.pairing.forgetAll(); self?.rebuildMacs(); self?.onToast?("Forgot all paired Macs")
        }
        let col = vstack([title, macRow, title2, pinLabel, digits, hstack([back, go, UIView(), forget], spacing: 12)], spacing: 14)
        col.alignment = .leading
        col.setCustomSpacing(26, after: macRow)
        pairing.addSubview(col)
        col.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            col.leadingAnchor.constraint(equalTo: pairing.leadingAnchor, constant: 28),
            col.trailingAnchor.constraint(lessThanOrEqualTo: pairing.trailingAnchor, constant: -20),
            col.centerYAnchor.constraint(equalTo: pairing.centerYAnchor),
        ])
        rebuildMacs()
    }

    private func rebuildMacs() {
        let macs = client.macs
        macRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if macs.isEmpty {
            macRow.addArrangedSubview(makeLabel("Searching… open \(Brand.cast) on the Mac (same Wi-Fi)", size: 18, color: Theme.dim))
            selectedMac = nil
            return
        }
        if let sel = selectedMac, !macs.contains(sel) { selectedMac = nil }
        if selectedMac == nil { selectedMac = macs.first }
        for m in macs {
            let paired = client.pairing.isPaired(m.macID)
            let title = paired ? "\(m.name) · paired" : m.name
            let b = makeButton(title, symbol: paired ? "checkmark.seal.fill" : "macbook", style: m == selectedMac ? .accent : .glass, fontSize: 19) { [weak self] in
                guard let self else { return }
                self.selectedMac = m
                if paired { self.client.connect(to: m, pin: nil) } else { self.rebuildMacs() }
            }
            macRow.addArrangedSubview(b)
        }
    }

    private func typePin(_ d: String) {
        guard pin.count < 6 else { return }
        pin += d; renderPin()
        if pin.count == 6 { pairSelected() }
    }
    private func backspacePin() { if !pin.isEmpty { pin.removeLast(); renderPin() } }
    private func renderPin() {
        let chars = Array(pin).map(String.init) + Array(repeating: "_", count: 6 - pin.count)
        pinLabel.text = chars.joined(separator: " ")
    }

    private func pairSelected() {
        guard let mac = selectedMac else { onToast?("No Mac found yet. Open \(Brand.cast) on your Mac"); return }
        guard pin.count == 6 else { onToast?("Type all 6 digits of the code"); return }
        client.connect(to: mac, pin: pin)
    }

    private func showPairing(_ show: Bool) {
        UIView.animate(withDuration: 0.2) { self.pairing.alpha = show ? 1 : 0 }
        pairing.isUserInteractionEnabled = show
        if show { client.startBrowsing(); rebuildMacs() }
    }

    // MARK: remote control

    private func toggleControl() {
        client.video.controlEnabled.toggle()
        let on = client.video.controlEnabled
        restyle(controlButton, title: on ? "Control" : "View only", symbol: on ? "cursorarrow.click" : "eye", style: on ? .accent : .glass)
        onToast?(on ? "Taps and pinches on the picture now control your Mac" : "View only: the Mac won't receive taps")
    }

    private func toggleKeyboard() {
        if keyInput.isFirstResponder {
            keyInput.resignFirstResponder(); keyBar.isHidden = true
        } else {
            keyInput.becomeFirstResponder(); keyBar.isHidden = false
        }
    }

    private func buildKeyBar(width: CGFloat, bottom: CGFloat) {
        keyBar.frame = CGRect(x: 8, y: bottom - 70, width: width - 16, height: 62)
        keyBar.backgroundColor = UIColor(white: 0, alpha: 0.7)
        keyBar.layer.cornerRadius = 18
        keyBar.isHidden = true
        var items: [UIView] = []
        for (label, name) in [("⌘", "cmd"), ("⌥", "opt"), ("⌃", "ctrl"), ("⇧", "shift")] {
            let b = makeButton(label, fontSize: 20) { [weak self] in self?.toggleModifier(name) }
            modifierButtons[name] = b
            items.append(b)
        }
        let keys: [(String, UInt16)] = [("esc", MacKey.escape), ("tab", MacKey.tab), ("←", MacKey.left), ("↑", MacKey.up),
                                        ("↓", MacKey.down), ("→", MacKey.right), ("⏎", MacKey.returnKey), ("⌫", MacKey.delete)]
        for (label, code) in keys {
            items.append(makeButton(label, fontSize: 18) { [weak self] in self?.sendKey(code) })
        }
        items.append(makeButton(symbol: "keyboard.chevron.compact.down", fontSize: 18) { [weak self] in self?.toggleKeyboard() })
        let row = hstack(items, spacing: 6)
        row.distribution = .fillEqually
        keyBar.addSubview(row)
        row.pin(to: keyBar, insets: UIEdgeInsets(top: 6, left: 8, bottom: 6, right: 8))
    }

    private func toggleModifier(_ name: String) {
        if modifiers.contains(name) { modifiers.remove(name) } else { modifiers.insert(name) }
        renderModifiers()
    }

    private func renderModifiers() {
        for (name, b) in modifierButtons {
            var cfg = b.configuration
            cfg?.baseBackgroundColor = modifiers.contains(name) ? Theme.accent : UIColor.white.withAlphaComponent(0.12)
            cfg?.baseForegroundColor = modifiers.contains(name) ? .black : Theme.ink
            b.configuration = cfg
        }
    }

    /// Modifiers apply to the next key only, like sticky keys.
    private func sendKey(_ code: UInt16) {
        client.send(.key(code: code, command: modifiers.contains("cmd"), shift: modifiers.contains("shift"),
                         option: modifiers.contains("opt"), control: modifiers.contains("ctrl")))
        if !modifiers.isEmpty { modifiers.removeAll(); renderModifiers() }
    }

    private func typed(_ text: String) {
        if text == "\n" { sendKey(MacKey.returnKey); return }
        if modifiers.isEmpty { client.send(.text(text)); return }
        for ch in text.lowercased() {
            if let code = MacKey.letters[ch] { sendKey(code) }
        }
    }

    // MARK: status

    private func toggleMute() {
        client.audio.isMuted.toggle()
        let m = client.audio.isMuted
        restyle(muteButton, title: m ? "Muted" : "Sound", symbol: m ? "speaker.slash.fill" : "speaker.wave.2.fill", style: .glass)
    }

    private func restyle(_ b: UIButton, title: String, symbol: String, style: ButtonStyle) {
        var cfg = b.configuration
        var t = AttributedString(title)
        t.font = .systemFont(ofSize: 16, weight: .semibold)
        cfg?.attributedTitle = t
        cfg?.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
        cfg?.baseBackgroundColor = style == .accent ? Theme.accent : UIColor.white.withAlphaComponent(0.12)
        cfg?.baseForegroundColor = style == .accent ? UIColor(white: 0, alpha: 0.9) : Theme.ink
        b.configuration = cfg
    }

    private func apply(_ s: CastClient.State) {
        switch s {
        case .idle: status.text = "Not connected"
        case .searching: status.text = "Looking for your Mac…"
        case .connecting: status.text = "Connecting…"
        case .waitingForVideo:
            status.text = "Connected. Waiting for the Mac to start casting"
            showPairing(false)
            rebuildMacs()
        case .live:
            status.text = client.macAllowsControl ? "Live · tap or pinch the picture to control the Mac" : "Live · allow Accessibility on the Mac to control it"
            showPairing(false)
        case .failed(let m):
            status.text = m
            pin = ""; renderPin()
            if !client.pairing.isPaired(selectedMac?.macID) || client.autoConnectPaused { showPairing(true) }
            onToast?(m)
        }
    }
}

/// Invisible view that brings up the iPhone keyboard and forwards every keystroke.
final class KeyCaptureView: UIView, UIKeyInput {
    var onText: ((String) -> Void)?
    var onBackspace: (() -> Void)?
    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var spellCheckingType: UITextSpellCheckingType = .no
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no

    override var canBecomeFirstResponder: Bool { true }
    var hasText: Bool { true }
    func insertText(_ text: String) { onText?(text) }
    func deleteBackward() { onBackspace?() }
}

private extension Array {
    func appending(_ e: Element) -> [Element] { self + [e] }
}
