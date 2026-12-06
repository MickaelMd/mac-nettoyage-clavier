// NettoyageClavier.swift
// Verrouille le clavier du Mac pendant une durée choisie (nettoyage).
// Interface native, fenêtre translucide, Liquid Glass sur macOS 26 et plus récent.
// Construction : bash build.sh

import Cocoa
import ApplicationServices

// MARK: - Blocage du clavier

final class KeyLock {
    fileprivate var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isActive: Bool { tap != nil }

    /// Retourne false si une permission manque.
    func start() -> Bool {
        let keyMask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << 14) // touches système (volume, luminosité, lecture)

        let callback: CGEventTapCallBack = { _, type, event, refcon in
            // Si macOS coupe le blocage, on le réactive aussitôt.
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let refcon = refcon {
                    let lock = Unmanaged<KeyLock>.fromOpaque(refcon).takeUnretainedValue()
                    if let t = lock.tap { CGEvent.tapEnable(tap: t, enable: true) }
                }
                return Unmanaged.passUnretained(event)
            }
            return nil // l'événement clavier est avalé
        }

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let t = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: keyMask,
            callback: callback,
            userInfo: refcon
        ) else { return false }

        tap = t
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        return true
    }

    func stop() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil
        source = nil
    }
}

// MARK: - Anneau de progression

final class RingView: NSView {
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private let lineWidth: CGFloat = 6

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        for l in [track, arc] {
            l.fillColor = nil
            l.lineWidth = lineWidth
            l.lineCap = .round
            layer?.addSublayer(l)
        }
        arc.strokeEnd = 1
        arc.opacity = 0
        refreshColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let radius = (min(bounds.width, bounds.height) - lineWidth) / 2
        let path = CGMutablePath()
        // Départ en haut, sens horaire
        path.addArc(center: CGPoint(x: bounds.midX, y: bounds.midY),
                    radius: radius,
                    startAngle: .pi / 2,
                    endAngle: .pi / 2 - 2 * .pi,
                    clockwise: true)
        for l in [track, arc] {
            l.frame = bounds
            l.path = path
        }
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            track.strokeColor = NSColor.labelColor.withAlphaComponent(0.1).cgColor
            arc.strokeColor = NSColor.controlAccentColor.cgColor
        }
    }

    func setArcVisible(_ visible: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        arc.opacity = visible ? 1 : 0
        CATransaction.commit()
    }

    func setProgress(_ value: CGFloat, over duration: CFTimeInterval) {
        CATransaction.begin()
        if duration > 0 {
            CATransaction.setAnimationDuration(duration)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        } else {
            CATransaction.setDisableActions(true)
        }
        arc.strokeEnd = value
        CATransaction.commit()
    }
}

// MARK: - Disque en verre

/// Liquid Glass sur macOS 26+, matériau translucide classique avant.
func makeGlassDisc(content: NSView, diameter: CGFloat) -> NSView {
    #if compiler(>=6.2)
    if #available(macOS 26.0, *) {
        let glass = NSGlassEffectView()
        glass.cornerRadius = diameter / 2
        glass.contentView = content
        return glass
    }
    #endif
    let fx = NSVisualEffectView()
    fx.material = .popover
    fx.blendingMode = .withinWindow
    fx.state = .active
    fx.wantsLayer = true
    fx.layer?.cornerRadius = diameter / 2
    fx.layer?.masksToBounds = true
    content.translatesAutoresizingMaskIntoConstraints = false
    fx.addSubview(content)
    NSLayoutConstraint.activate([
        content.leadingAnchor.constraint(equalTo: fx.leadingAnchor),
        content.trailingAnchor.constraint(equalTo: fx.trailingAnchor),
        content.topAnchor.constraint(equalTo: fx.topAnchor),
        content.bottomAnchor.constraint(equalTo: fx.bottomAnchor)
    ])
    return fx
}

// MARK: - Contrôles avec bulle liquide

/// Sélecteur de durée + bouton principal.
/// Une bulle translucide suit la souris d'un bouton à l'autre : elle glisse avec un ressort
/// et s'étire un peu dans le sens du déplacement.
final class LiquidControls: NSView {
    enum ButtonStyle { case accent, neutral }

    static let size = NSSize(width: 280, height: 100)

    var onSelect: ((Int) -> Void)?
    var onButton: (() -> Void)?

    var selectedIndex = 1 {
        didSet {
            guard selectedIndex != oldValue else { return }
            let r = segmentRect(selectedIndex)
            place(selection, to: r, radius: r.height / 2, animated: !reduceMotion, stretch: true)
            applyColors()
        }
    }
    var segmentsEnabled = true {
        didSet {
            applyColors()
            updateBubble()
        }
    }
    var buttonTitle = "" {
        didSet { buttonText.string = buttonTitle }
    }
    var buttonStyle: ButtonStyle = .accent {
        didSet { applyColors() }
    }

    // Géométrie (grille de 4 px)
    private let labels = ["30 s", "1 min", "2 min", "5 min", "10 min"]
    private let width = LiquidControls.size.width
    private let segInset: CGFloat = 4
    private let segHeight: CGFloat = 36
    private let buttonHeight: CGFloat = 44
    private let rowGap: CGFloat = 20

    private var trackRect: CGRect {
        CGRect(x: 0, y: buttonHeight + rowGap, width: width, height: segHeight)
    }
    private var buttonRect: CGRect {
        CGRect(x: 0, y: 0, width: width, height: buttonHeight)
    }
    private var segWidth: CGFloat { (width - 2 * segInset) / CGFloat(labels.count) }

    private func segmentRect(_ i: Int) -> CGRect {
        CGRect(x: segInset + CGFloat(i) * segWidth,
               y: trackRect.minY + segInset,
               width: segWidth,
               height: segHeight - 2 * segInset)
    }
    /// 0...4 = durées, 5 = bouton
    private func rect(for item: Int) -> CGRect {
        item < labels.count ? segmentRect(item) : buttonRect
    }
    private func isEnabled(_ item: Int) -> Bool {
        item < labels.count ? segmentsEnabled : true
    }

    // Couches
    private let track = CALayer()
    private let selection = CALayer()
    private let buttonFill = CALayer()
    private let bubble = CALayer()
    private var segTexts: [CATextLayer] = []
    private var buttonText = CATextLayer()

    // Survol
    private var hovered: Int?
    private var pressed: Int?
    private var bubbleVisible = false

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    private var backingScale: CGFloat {
        window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    // MARK: Init

    override init(frame frameRect: NSRect) {
        super.init(frame: NSRect(origin: .zero, size: LiquidControls.size))
        wantsLayer = true
        guard let root = layer else { return }

        track.frame = trackRect
        track.cornerRadius = segHeight / 2
        track.borderWidth = 1

        let sel = segmentRect(selectedIndex)
        selection.bounds = CGRect(origin: .zero, size: sel.size)
        selection.position = CGPoint(x: sel.midX, y: sel.midY)
        selection.cornerRadius = sel.height / 2

        buttonFill.frame = buttonRect
        buttonFill.cornerRadius = buttonHeight / 2

        bubble.opacity = 0
        bubble.borderWidth = 1
        bubble.shadowOpacity = 0.18
        bubble.shadowRadius = 10
        bubble.shadowOffset = CGSize(width: 0, height: -2)
        bubble.shadowColor = NSColor.black.cgColor

        [track, selection, buttonFill, bubble].forEach { root.addSublayer($0) }

        for (i, s) in labels.enumerated() {
            let t = makeText(s, in: segmentRect(i), size: 13, weight: .medium)
            segTexts.append(t)
            root.addSublayer(t)
        }
        buttonText = makeText("", in: buttonRect, size: 15, weight: .medium)
        root.addSublayer(buttonText)

        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override var intrinsicContentSize: NSSize { LiquidControls.size }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func makeText(_ s: String, in rect: CGRect, size: CGFloat, weight: NSFont.Weight) -> CATextLayer {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        let lineHeight = ceil(font.ascender - font.descender + font.leading)
        let t = CATextLayer()
        t.font = font
        t.fontSize = size
        t.string = s
        t.alignmentMode = .center
        t.contentsScale = backingScale
        t.frame = CGRect(x: rect.minX, y: rect.midY - lineHeight / 2, width: rect.width, height: lineHeight)
        return t
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        (segTexts + [buttonText]).forEach { $0.contentsScale = backingScale }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    // MARK: Couleurs

    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let label = NSColor.labelColor

            track.backgroundColor = label.withAlphaComponent(0.07).cgColor
            track.borderColor = label.withAlphaComponent(0.08).cgColor

            selection.backgroundColor = NSColor.controlAccentColor.cgColor
            selection.opacity = segmentsEnabled ? 1 : 0.45

            for (i, t) in segTexts.enumerated() {
                if i == selectedIndex {
                    t.foregroundColor = NSColor.white.withAlphaComponent(segmentsEnabled ? 1 : 0.9).cgColor
                } else {
                    t.foregroundColor = label.withAlphaComponent(segmentsEnabled ? 0.85 : 0.35).cgColor
                }
            }

            switch buttonStyle {
            case .accent:
                buttonFill.backgroundColor = NSColor.controlAccentColor.cgColor
                buttonText.foregroundColor = NSColor.white.cgColor
            case .neutral:
                buttonFill.backgroundColor = label.withAlphaComponent(0.10).cgColor
                buttonText.foregroundColor = label.cgColor
            }

            bubble.backgroundColor = label.withAlphaComponent(0.12).cgColor
            bubble.borderColor = label.withAlphaComponent(0.16).cgColor
        }
    }

    // MARK: Mouvement liquide

    /// Déplace une couche vers un rectangle avec un ressort, en l'étirant dans le sens du trajet.
    private func place(_ layer: CALayer, to rect: CGRect, radius: CGFloat, animated: Bool, stretch: Bool) {
        let pres = layer.presentation() ?? layer
        let fromPos = pres.position
        let fromSize = pres.bounds.size
        let fromRadius = pres.cornerRadius
        let toPos = CGPoint(x: rect.midX, y: rect.midY)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.bounds = CGRect(origin: .zero, size: rect.size)
        layer.position = toPos
        layer.cornerRadius = radius
        CATransaction.commit()

        let keys = ["position.x", "position.y", "bounds.size.width", "bounds.size.height", "cornerRadius"]
        guard animated else {
            keys.forEach { layer.removeAnimation(forKey: "sp." + $0) }
            return
        }

        func spring(_ key: String, _ from: CGFloat, _ to: CGFloat) {
            guard from != to else { layer.removeAnimation(forKey: "sp." + key); return }
            let a = CASpringAnimation(keyPath: key)
            a.fromValue = from
            a.toValue = to
            a.mass = 1
            a.stiffness = 300
            a.damping = 22
            a.duration = a.settlingDuration
            layer.add(a, forKey: "sp." + key)
        }
        spring("position.x", fromPos.x, toPos.x)
        spring("position.y", fromPos.y, toPos.y)
        spring("bounds.size.width", fromSize.width, rect.width)
        spring("bounds.size.height", fromSize.height, rect.height)
        spring("cornerRadius", fromRadius, radius)

        guard stretch else { return }
        let dx = toPos.x - fromPos.x
        let dy = toPos.y - fromPos.y
        let distance = hypot(dx, dy)
        guard distance > 2 else { return }

        let amount = min(distance / 200, 0.2)
        let horizontal = abs(dx) >= abs(dy)

        func wobble(_ key: String, _ peak: CGFloat) {
            let k = CAKeyframeAnimation(keyPath: key)
            k.values = [1, peak, 1]
            k.keyTimes = [0, 0.35, 1]
            k.timingFunctions = [CAMediaTimingFunction(name: .easeOut),
                                 CAMediaTimingFunction(name: .easeInEaseOut)]
            k.duration = 0.5
            layer.add(k, forKey: "wobble." + key)
        }
        wobble(horizontal ? "transform.scale.x" : "transform.scale.y", 1 + amount)
        wobble(horizontal ? "transform.scale.y" : "transform.scale.x", 1 - amount * 0.6)
    }

    private func updateBubble() {
        guard let item = hovered, isEnabled(item) else {
            hideBubble()
            return
        }
        var r = rect(for: item)
        if pressed == item { r = r.insetBy(dx: 3, dy: 3) }

        if bubbleVisible {
            place(bubble, to: r, radius: r.height / 2, animated: !reduceMotion, stretch: true)
        } else {
            bubble.removeAllAnimations()
            place(bubble, to: r, radius: r.height / 2, animated: false, stretch: false)
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.18)
            bubble.opacity = 1
            CATransaction.commit()
            bubbleVisible = true
        }
    }

    private func hideBubble() {
        guard bubbleVisible else { return }
        bubbleVisible = false
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.2)
        bubble.opacity = 0
        CATransaction.commit()
    }

    // MARK: Souris

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    private func item(at p: CGPoint) -> Int? {
        if buttonRect.contains(p) { return labels.count }
        if trackRect.contains(p) {
            let i = Int(((p.x - segInset) / segWidth).rounded(.down))
            return min(max(i, 0), labels.count - 1)
        }
        return nil // entre les deux rangées : la bulle reste où elle est
    }

    private func updateHover(_ event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = item(at: p), i != hovered || !bubbleVisible {
            hovered = i
            updateBubble()
        }
    }

    override func mouseEntered(with event: NSEvent) { updateHover(event) }
    override func mouseMoved(with event: NSEvent) { updateHover(event) }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
        pressed = nil
        hideBubble()
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = item(at: p), isEnabled(i) {
            hovered = i
            pressed = i
            updateBubble()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if item(at: p) != pressed, pressed != nil {
            pressed = nil
            updateBubble()
        }
    }

    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let wasPressed = pressed
        pressed = nil
        if let was = wasPressed, item(at: p) == was { fire(was) }
        updateBubble()
    }

    private func fire(_ item: Int) {
        if item == labels.count {
            onButton?()
        } else {
            selectedIndex = item
            onSelect?(item)
        }
    }
}

// MARK: - Application

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!

    private let ring = RingView(frame: .zero)
    private let timeLabel = NSTextField(labelWithString: "01:00")
    private let stateLabel = NSTextField(labelWithString: "Prêt")
    private let caption = NSTextField(labelWithString: "")
    private let controls = LiquidControls(frame: .zero)

    private let durations = [30, 60, 120, 300, 600]
    private let lock = KeyLock()
    private var timer: Timer?
    private var remaining = 0
    private var total = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        buildMenu()
        buildWindow()
        renderIdle()
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: Construction

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quitter Nettoyage clavier",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = main
    }

    private func buildWindow() {
        // Textes du disque
        timeLabel.font = .monospacedDigitSystemFont(ofSize: 44, weight: .medium)
        timeLabel.textColor = .labelColor
        timeLabel.alignment = .center
        stateLabel.font = .systemFont(ofSize: 13, weight: .regular)
        stateLabel.textColor = .secondaryLabelColor
        stateLabel.alignment = .center

        let inner = NSView()
        for v in [timeLabel, stateLabel] {
            v.translatesAutoresizingMaskIntoConstraints = false
            inner.addSubview(v)
        }
        NSLayoutConstraint.activate([
            timeLabel.centerXAnchor.constraint(equalTo: inner.centerXAnchor),
            timeLabel.centerYAnchor.constraint(equalTo: inner.centerYAnchor, constant: -8),
            stateLabel.centerXAnchor.constraint(equalTo: inner.centerXAnchor),
            stateLabel.topAnchor.constraint(equalTo: timeLabel.bottomAnchor, constant: 4)
        ])

        // Scène : anneau + disque en verre
        let stageSize: CGFloat = 208
        let discSize: CGFloat = 176
        let disc = makeGlassDisc(content: inner, diameter: discSize)
        let stage = NSView()
        ring.translatesAutoresizingMaskIntoConstraints = false
        disc.translatesAutoresizingMaskIntoConstraints = false
        stage.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(ring)
        stage.addSubview(disc)
        NSLayoutConstraint.activate([
            stage.widthAnchor.constraint(equalToConstant: stageSize),
            stage.heightAnchor.constraint(equalToConstant: stageSize),
            ring.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            ring.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            ring.topAnchor.constraint(equalTo: stage.topAnchor),
            ring.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
            disc.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            disc.centerYAnchor.constraint(equalTo: stage.centerYAnchor),
            disc.widthAnchor.constraint(equalToConstant: discSize),
            disc.heightAnchor.constraint(equalToConstant: discSize)
        ])

        // Contrôles
        controls.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            controls.widthAnchor.constraint(equalToConstant: LiquidControls.size.width),
            controls.heightAnchor.constraint(equalToConstant: LiquidControls.size.height)
        ])
        controls.onSelect = { [weak self] _ in
            guard let self = self, !self.lock.isActive else { return }
            self.renderIdle()
        }
        controls.onButton = { [weak self] in self?.toggle() }

        caption.font = .systemFont(ofSize: 12, weight: .regular)
        caption.textColor = .secondaryLabelColor
        caption.alignment = .center

        let stack = NSStackView(views: [stage, controls, caption])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 24
        stack.setCustomSpacing(16, after: controls)
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Fond translucide : on voit le bureau à travers la fenêtre.
        // Matériaux possibles : .underWindowBackground (doux), .hudWindow (plus sombre),
        // .sidebar (plus clair), .popover.
        let background = NSVisualEffectView()
        background.material = .underWindowBackground
        background.blendingMode = .behindWindow
        background.state = .active
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: background.topAnchor, constant: 48),
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 40),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -40)
        ])

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 444),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Nettoyage clavier"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = background
        window.setContentSize(NSSize(width: 360, height: 444))
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: États

    private func format(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func renderIdle() {
        timeLabel.stringValue = format(durations[controls.selectedIndex])
        stateLabel.stringValue = "Prêt"
        caption.stringValue = "La souris et le trackpad restent actifs"
        controls.buttonTitle = "Verrouiller le clavier"
        controls.buttonStyle = .accent
        controls.segmentsEnabled = true
        ring.setArcVisible(false)
    }

    private func renderLocked() {
        stateLabel.stringValue = "Clavier verrouillé"
        caption.stringValue = "Déverrouillage automatique à la fin"
        controls.buttonTitle = "Déverrouiller"
        controls.buttonStyle = .neutral
        controls.segmentsEnabled = false
        updateTime()
    }

    private func updateTime() {
        timeLabel.stringValue = format(remaining)
    }

    // MARK: Actions

    private func toggle() {
        lock.isActive ? unlock() : startLock()
    }

    private func startLock() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(opts) else {
            alert("Autorisation requise",
                  "Active Nettoyage clavier dans Réglages Système > Confidentialité et sécurité > Accessibilité, puis relance l'app")
            return
        }
        guard lock.start() else {
            _ = CGRequestListenEventAccess()
            alert("Autorisation requise",
                  "Active aussi Nettoyage clavier dans Surveillance de l'entrée (Confidentialité et sécurité), puis relance l'app")
            return
        }

        total = durations[controls.selectedIndex]
        remaining = total
        ring.setProgress(1, over: 0)
        ring.setArcVisible(true)
        renderLocked()
        ring.setProgress(CGFloat(remaining - 1) / CGFloat(total), over: 1)

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.remaining -= 1
            if self.remaining <= 0 {
                self.unlock()
            } else {
                self.updateTime()
                self.ring.setProgress(CGFloat(self.remaining - 1) / CGFloat(self.total), over: 1)
            }
        }
    }

    private func unlock() {
        timer?.invalidate()
        timer = nil
        lock.stop()
        renderIdle()
        if let sound = NSSound(named: NSSound.Name("Glass")) { sound.play() } else { NSSound.beep() }
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.beginSheetModal(for: window)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { lock.stop() }
}

// MARK: - Point d'entrée

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
