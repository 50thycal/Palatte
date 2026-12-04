#if canImport(UIKit)
import UIKit
import KeyPaletteCore

/// One key. It tracks its own touch, so a swipe up, a long press and a
/// space-bar drag are all decided here and reported through closures.
final class KeyView: UIView {
    enum Style { case letter, action, hot, plain }

    private enum Mode { case tap, alt, down, hold, trackpad, repeating, accents, wordSwipe, punct, stroke }

    var onPress: (() -> Void)?
    var onTap: (() -> Void)?
    var onAlt: (() -> Void)?
    var onHold: (() -> Void)?
    /// Called with whole steps while dragging along a trackpad key (space).
    var onTrackpad: ((Int) -> Void)?
    /// Called repeatedly while held (backspace).
    var onRepeat: (() -> Void)?
    /// Delete a word: swiping left on the delete key, and holding it for a while.
    var onWordDelete: (() -> Void)?
    /// The accented letters to offer while a letter key is held (empty: none).
    var accentsProvider: (() -> [String])?
    /// An accented letter was picked from the strip.
    var onAccent: ((String) -> Void)?
    /// Space bar only: after a hold (select mode), sliding sideways reports whole-word steps.
    var onHoldDrag: ((Int) -> Void)?
    /// Space bar only: swipe up, then left for a comma or right (or straight up) for a period.
    var onPunctuation: ((String) -> Void)?
    /// What swiping down types (the opposite case of a tap), read when the swipe starts; nil: no swipe down.
    var downProvider: (() -> String?)?
    var onDown: (() -> Void)?
    /// Letter keys in the Gestures layout: a long stroke (more than about a key) types
    /// space or punctuation instead of the key (see `Stroke`).
    var onStroke: ((Stroke) -> Void)?
    private var strokeDelta = CGPoint.zero

    private let label = UILabel()
    private let altLabel = UILabel()
    /// Small hints in the top corners of the space bar: the comma and the period gestures
    private let leftCorner = UILabel()
    private let rightCorner = UILabel()
    /// The thumb that follows the finger while dragging the cursor along the space bar
    private var slider: UIView?
    private var sliderRestoreText: String?
    private var style: Style = .letter
    private var accent: UIColor = .systemBlue
    private var mode: Mode = .tap
    private var start = CGPoint.zero
    private var lastX: CGFloat = 0
    private var holdTimer: Timer?
    private var repeatTimer: Timer?
    private var hasAlt = false
    private var hasHold = false
    /// The enlarged preview of the key being pressed (letter keys only)
    private var bubble: UIView?
    private var bubbleLabel: UILabel?
    /// The strip of accented letters shown while a letter key is held
    private var strip: UIView?
    private var stripCells: [UILabel] = []
    private var stripChoices: [String] = []
    private var stripSelected = 0
    private var wordAnchor: CGFloat = 0
    private var repeatTicks = 0

    static let wordSwipeStart: CGFloat = 26
    static let wordSwipeStep: CGFloat = 34
    static let swipeUp: CGFloat = 22
    /// Sideways travel after swiping up on space that picks the comma instead of the period
    static let punctuationSide: CGFloat = 14
    /// Further sideways than this picks the outer cell: "!" on the left, "?" on the right
    static let punctuationFar: CGFloat = 52
    /// A little longer than swipe up: fast typing drags downwards by accident more often
    static let swipeDown: CGFloat = 26
    static let trackpadStart: CGFloat = 10
    static let trackpadStep: CGFloat = 9
    /// How far a held space slides per word of selection
    static let selectStep: CGFloat = 22

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 6
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 0
        layer.shadowOffset = CGSize(width: 0, height: 1)
        isMultipleTouchEnabled = false
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.5
        altLabel.textAlignment = .right
        altLabel.font = .systemFont(ofSize: 10)
        for l in [leftCorner, rightCorner] {
            l.font = .systemFont(ofSize: 14, weight: .bold)
            l.isHidden = true
            addSubview(l)
        }
        leftCorner.textAlignment = .left
        rightCorner.textAlignment = .right
        addSubview(label)
        addSubview(altLabel)
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(text: String, alt: String? = nil, style: Style, accent: UIColor = .systemBlue,
                   fontSize: CGFloat = 22, hasHold: Bool = false, accessibilityLabel: String? = nil) {
        self.style = style
        self.accent = accent
        self.hasAlt = alt != nil
        self.hasHold = hasHold
        label.text = text
        label.font = style == .hot ? .systemFont(ofSize: min(fontSize, 15), weight: .semibold) : .systemFont(ofSize: fontSize)
        altLabel.text = alt
        altLabel.isHidden = alt == nil
        self.accessibilityLabel = accessibilityLabel ?? text
        applyColors(pressed: false)
        setNeedsLayout()
    }

    /// Change what the key shows without touching its state (a finger may be holding it).
    func setText(_ text: String) {
        label.text = text
        accessibilityLabel = text
    }

    /// If the key is taken off the keyboard while a finger is down on it, its pop-ups would
    /// stay behind (they live in the keyboard view, not in the key): take them away now.
    override func willMove(toSuperview newSuperview: UIView?) {
        super.willMove(toSuperview: newSuperview)
        if newSuperview == nil {
            holdTimer?.invalidate()
            repeatTimer?.invalidate()
            hideBubble(animated: false)
            hideStrip(animated: false)
        }
    }

    /// Small hint characters in the top corners (space bar: "," left, "." right).
    func setCorners(left: String?, right: String?) {
        leftCorner.text = left
        rightCorner.text = right
        leftCorner.isHidden = left == nil
        rightCorner.isHidden = right == nil
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        leftCorner.frame = CGRect(x: 8, y: 3, width: 34, height: 16)
        rightCorner.frame = CGRect(x: bounds.width - 42, y: 3, width: 34, height: 16)
        let hot = style == .hot && hasAlt
        label.frame = bounds.insetBy(dx: 2, dy: 0).offsetBy(dx: 0, dy: hot ? 5 : 0)
        altLabel.frame = CGRect(x: 2, y: 2, width: bounds.width - 6, height: 12)
        altLabel.font = .systemFont(ofSize: style == .hot ? 9 : 10)
    }

    private func applyColors(pressed: Bool) {
        switch style {
        case .letter:
            backgroundColor = pressed ? Theme.keyDown : Theme.key
            label.textColor = Theme.text
            altLabel.textColor = Theme.muted
            leftCorner.textColor = Theme.muted
            rightCorner.textColor = Theme.muted
        case .action, .plain:
            backgroundColor = pressed ? Theme.key : Theme.keyAction
            label.textColor = Theme.text
            altLabel.textColor = Theme.muted
        case .hot:
            backgroundColor = pressed ? accent.withAlphaComponent(0.75) : accent
            label.textColor = .white
            altLabel.textColor = UIColor.white.withAlphaComponent(0.75)
        }
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        start = t.location(in: self)
        lastX = start.x
        mode = .tap
        applyColors(pressed: true)
        showBubble()
        onPress?()
        holdTimer?.invalidate()
        if onRepeat != nil {
            // The first tap already deleted; start repeating after a pause
            holdTimer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self] _ in self?.beginRepeating() }
        } else if hasHold {
            holdTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { [weak self] _ in self?.fireHold() }
        } else if accentsProvider != nil {
            holdTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in self?.fireAccents() }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        let p = t.location(in: self)
        let dx = p.x - start.x
        let dy = p.y - start.y

        if onTrackpad != nil {
            // Space bar held: select mode is open, and sliding moves the selection's edge by words
            if mode == .hold {
                if let onHoldDrag {
                    let steps = Int((p.x - lastX) / Self.selectStep)
                    if steps != 0 {
                        onHoldDrag(steps)
                        lastX += CGFloat(steps) * Self.selectStep
                    }
                }
                return
            }
            // Space bar: up first (then left or right) is punctuation; sideways first is the cursor
            if onPunctuation != nil, mode == .tap, dy < -Self.swipeUp, abs(dy) > abs(dx) {
                mode = .punct
                holdTimer?.invalidate()
                showPunctuationStrip()
            }
            if mode == .punct {
                if dy > -Self.swipeUp / 2 {
                    mode = .tap   // the finger came back down: cancel
                    hideStrip()
                } else {
                    select(Self.punctuationCell(dx: dx))
                }
                return
            }
            if mode == .tap && abs(dx) > Self.trackpadStart {
                mode = .trackpad
                holdTimer?.invalidate()
                lastX = p.x
                showSlider(at: p.x)
            }
            if mode == .trackpad {
                moveSlider(to: p.x)
                let steps = Int((p.x - lastX) / Self.trackpadStep)
                if steps != 0 {
                    onTrackpad?(steps)
                    lastX += CGFloat(steps) * Self.trackpadStep
                }
            }
            return
        }

        if mode == .accents {
            if let strip { updateStripSelection(at: t.location(in: strip)) }
            return
        }

        // A long stroke beats this key's own flicks (symbol up, capital down)
        if onStroke != nil, mode == .tap || mode == .alt || mode == .down || mode == .stroke {
            strokeDelta = CGPoint(x: dx, y: dy)
            if mode != .stroke, Stroke.classify(dx: Double(dx), dy: Double(dy), keyWidth: Double(bounds.width)) != nil {
                mode = .stroke
                holdTimer?.invalidate()
                altLabel.font = .systemFont(ofSize: style == .hot ? 9 : 10)
                hideBubble()
                applyColors(pressed: false)
            }
            if mode == .stroke { return }
        }

        if onWordDelete != nil {
            // Swiping left on delete removes whole words, one more per step further
            if mode == .tap || mode == .repeating, dx < -Self.wordSwipeStart {
                mode = .wordSwipe
                holdTimer?.invalidate()
                repeatTimer?.invalidate()
                wordAnchor = p.x
                onWordDelete?()
            } else if mode == .wordSwipe {
                let steps = Int((wordAnchor - p.x) / Self.wordSwipeStep)
                if steps > 0 {
                    for _ in 0..<steps { onWordDelete?() }
                    wordAnchor -= CGFloat(steps) * Self.wordSwipeStep
                }
            }
            return
        }

        if downProvider != nil, mode == .tap || mode == .down {
            if dy > Self.swipeDown && abs(dy) > abs(dx) {
                if mode != .down, let text = downProvider?() {
                    mode = .down
                    holdTimer?.invalidate()
                    morphBubble(to: text, highlighted: true)
                }
                return
            } else if mode == .down && dy < Self.swipeDown / 2 {
                mode = .tap
                morphBubble(to: label.text, highlighted: false)
            }
            if mode == .down { return }
        }

        guard hasAlt, mode == .tap || mode == .alt else { return }
        if dy < -Self.swipeUp && abs(dy) > abs(dx) {
            if mode != .alt {
                mode = .alt
                holdTimer?.invalidate()
                altLabel.font = .systemFont(ofSize: 16, weight: .semibold)
                morphBubble(toAlt: true)
            }
        } else if mode == .alt && dy > -Self.swipeUp / 2 {
            mode = .tap
            altLabel.font = .systemFont(ofSize: style == .hot ? 9 : 10)
            morphBubble(toAlt: false)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let finished = mode
        let stroke = finished == .stroke
            ? Stroke.classify(dx: Double(strokeDelta.x), dy: Double(strokeDelta.y), keyWidth: Double(bounds.width)) : nil
        let picked = (finished == .accents || finished == .punct) && stripSelected < stripChoices.count ? stripChoices[stripSelected] : nil
        cleanup()
        switch finished {
        case .tap: onTap?()
        case .alt: onAlt?()
        case .down: onDown?()
        case .accents: if let picked { onAccent?(picked) }
        case .punct: if let picked { onPunctuation?(picked) }
        // A stroke that came back short of the threshold types nothing
        case .stroke: if let stroke { onStroke?(stroke) }
        case .hold, .trackpad, .repeating, .wordSwipe: break
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        cleanup()
    }

    private func cleanup() {
        holdTimer?.invalidate()
        repeatTimer?.invalidate()
        holdTimer = nil
        repeatTimer = nil
        applyColors(pressed: false)
        altLabel.font = .systemFont(ofSize: style == .hot ? 9 : 10)
        mode = .tap
        hideBubble()
        hideStrip()
        hideSlider()
    }

    // MARK: Cursor slider

    /// Dragging along the space bar moves the cursor: a thumb follows the finger and the
    /// label turns into arrows, so it is clear the key is a slider now.
    private func showSlider(at x: CGFloat) {
        guard slider == nil else { return }
        let w: CGFloat = 56
        let v = UIView(frame: CGRect(x: 0, y: 4, width: w, height: max(bounds.height - 8, 10)))
        v.isUserInteractionEnabled = false
        v.backgroundColor = accent.withAlphaComponent(0.5)
        v.layer.cornerRadius = 6
        v.center.x = min(max(x, w / 2 + 2), bounds.width - w / 2 - 2)
        insertSubview(v, belowSubview: label)
        slider = v
        sliderRestoreText = label.text
        label.text = "\u{25C0}\u{FE0E}    \u{25B6}\u{FE0E}"
        v.alpha = 0
        v.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        UIView.animate(withDuration: 0.14, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            v.alpha = 1
            v.transform = .identity
        }
    }

    private func moveSlider(to x: CGFloat) {
        guard let v = slider else { return }
        let half = v.bounds.width / 2
        let target = min(max(x, half + 2), bounds.width - half - 2)
        UIView.animate(withDuration: 0.06, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
            v.center.x = target
        }
    }

    private func hideSlider() {
        guard let v = slider else { return }
        slider = nil
        if let t = sliderRestoreText { label.text = t }
        sliderRestoreText = nil
        UIView.animate(withDuration: 0.18, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            v.center.x = self.bounds.midX
            v.alpha = 0
        } completion: { _ in v.removeFromSuperview() }
    }

    // MARK: Key preview

    /// The pop-up shown above a letter key while it is held, like the system keyboard's.
    /// It lives in the keyboard view (not in the key) so it can rise above the key row.
    private func showBubble() {
        guard style == .letter, let host = superview, let text = label.text, text.count == 1, text != " " else { return }
        hideBubble(animated: false)
        let key = convert(bounds, to: host)
        let w = max(key.width * 1.4, 44)
        // Stay inside the keyboard: the top row's pop-up rises into the suggestion bar
        let h = min(max(key.height * 1.25, 30), max(key.minY - 4, 30))
        var x = key.midX - w / 2
        x = min(max(x, 2), host.bounds.width - w - 2)
        let v = UIView(frame: CGRect(x: x, y: max(0, key.minY - 4 - h), width: w, height: h))
        v.isUserInteractionEnabled = false
        v.backgroundColor = Theme.bubble
        v.layer.cornerRadius = 10
        v.layer.shadowColor = UIColor.black.cgColor
        v.layer.shadowOpacity = 0.35
        v.layer.shadowRadius = 4
        v.layer.shadowOffset = CGSize(width: 0, height: 2)
        let l = UILabel(frame: v.bounds)
        l.textAlignment = .center
        l.font = .systemFont(ofSize: min(h * 0.62, 34))
        l.textColor = Theme.text
        l.text = text
        v.addSubview(l)
        host.addSubview(v)
        v.alpha = 0
        v.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
        UIView.animate(withDuration: 0.1, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            v.alpha = 1
            v.transform = .identity
        }
        bubble = v
        bubbleLabel = l
        // Safety net: a pop-up is never meant to outlast a press by seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self, weak v] in
            if let v, self?.bubble === v { self?.hideBubble() }
        }
    }

    /// Swiping up turns the pop-up into the alternate character (and back).
    private func morphBubble(toAlt: Bool) {
        morphBubble(to: toAlt ? (altLabel.text ?? label.text) : label.text, highlighted: toAlt)
    }

    /// The pop-up changes to another character (swipe up or down) with a small bounce.
    private func morphBubble(to text: String?, highlighted: Bool) {
        guard let v = bubble, let l = bubbleLabel else { return }
        l.text = text
        v.backgroundColor = highlighted ? accent : Theme.bubble
        l.textColor = highlighted ? .white : Theme.text
        v.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
        UIView.animate(withDuration: 0.12, delay: 0, usingSpringWithDamping: 0.5, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            v.transform = highlighted ? CGAffineTransform(scaleX: 1.1, y: 1.1) : .identity
        }
    }

    private func hideBubble(animated: Bool = true) {
        guard let v = bubble else { return }
        bubble = nil
        bubbleLabel = nil
        if animated {
            UIView.animate(withDuration: 0.08, delay: 0.03, options: [.allowUserInteraction, .beginFromCurrentState]) {
                v.alpha = 0
                v.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
            } completion: { _ in v.removeFromSuperview() }
        } else {
            v.removeFromSuperview()
        }
    }

    private func fireHold() {
        guard mode == .tap else { return }
        mode = .hold
        onHold?()
    }

    private func beginRepeating() {
        guard mode == .tap else { return }
        mode = .repeating
        repeatTicks = 0
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.repeatTicks += 1
            // Held a while: speed up from letters to whole words, like the system keyboard
            if self.repeatTicks == 16, self.onWordDelete != nil {
                self.repeatTimer?.invalidate()
                self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.16, repeats: true) { [weak self] _ in self?.onWordDelete?() }
                self.onWordDelete?()
            } else {
                self.onRepeat?()
            }
        }
    }

    // MARK: Accents strip

    /// Holding a letter key opens a strip of its accented letters above it: slide to one
    /// and lift to type it. The first accent starts over the key.
    private func fireAccents() {
        guard mode == .tap, let host = superview, let list = accentsProvider?(), !list.isEmpty else { return }
        mode = .accents
        hideBubble()
        let key = convert(bounds, to: host)
        let rightHalf = key.midX > host.bounds.width / 2
        // On the right half the strip grows leftwards, with the first accent still over the key
        let choices = rightHalf ? Array(list.reversed()) : list
        let cellW: CGFloat = 38
        let h = min(max(key.height, 34), max(key.minY - 4, 34))
        let w = cellW * CGFloat(choices.count)
        var x = rightHalf ? key.maxX - w : key.minX
        x = min(max(x, 2), host.bounds.width - w - 2)
        presentStrip(choices, cellW: cellW, frame: CGRect(x: x, y: max(0, key.minY - 4 - h), width: w, height: h), in: host)
        // Start on the accent over the key
        let overKey = rightHalf ? choices.count - 1 : 0
        select(overKey)
    }

    /// Which of the strip's cells ("!" "," "." "?") a sideways offset picks. Straight up and a
    /// little to the right stay the period; a little to the left is the comma.
    static func punctuationCell(dx: CGFloat) -> Int {
        if dx < -punctuationFar { return 0 }
        if dx < -punctuationSide { return 1 }
        if dx > punctuationFar { return 3 }
        return 2
    }

    /// Space bar, swiped up: a small strip above the finger with "!" "," "." "?". The period
    /// is under the finger's start: straight up or slightly right types it; slightly left is
    /// the comma; further left is "!" and further right is "?".
    private func showPunctuationStrip() {
        guard let host = superview else { return }
        let key = convert(bounds, to: host)
        let touchX = convert(start, to: host).x
        let cellW: CGFloat = 52
        let h = min(max(key.height, 38), max(key.minY - 4, 38))
        let w = cellW * 4
        let x = min(max(touchX - w / 2, 2), host.bounds.width - w - 2)
        presentStrip(["!", ",", ".", "?"], cellW: cellW, frame: CGRect(x: x, y: max(0, key.minY - 4 - h), width: w, height: h), in: host)
        select(2)
    }

    /// A pop-up strip of cells, one per choice (accents, punctuation).
    private func presentStrip(_ choices: [String], cellW: CGFloat, frame: CGRect, in host: UIView) {
        hideStrip()
        stripChoices = choices
        let h = frame.height
        let v = UIView(frame: frame)
        v.isUserInteractionEnabled = false
        v.backgroundColor = Theme.bubble
        v.layer.cornerRadius = 8
        v.layer.shadowColor = UIColor.black.cgColor
        v.layer.shadowOpacity = 0.35
        v.layer.shadowRadius = 4
        v.layer.shadowOffset = CGSize(width: 0, height: 2)
        stripCells = []
        for (i, c) in choices.enumerated() {
            let l = UILabel(frame: CGRect(x: CGFloat(i) * cellW + 2, y: 2, width: cellW - 4, height: h - 4))
            l.text = c
            l.textAlignment = .center
            l.font = .systemFont(ofSize: 22)
            l.textColor = Theme.text
            l.layer.cornerRadius = 6
            l.layer.masksToBounds = true
            v.addSubview(l)
            stripCells.append(l)
        }
        host.addSubview(v)
        strip = v
        v.alpha = 0
        v.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        UIView.animate(withDuration: 0.12, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            v.alpha = 1
            v.transform = .identity
        }
    }

    private func updateStripSelection(at p: CGPoint) {
        guard let strip, !stripCells.isEmpty else { return }
        let w = strip.bounds.width / CGFloat(stripCells.count)
        select(min(max(Int(p.x / w), 0), stripCells.count - 1))
    }

    private func select(_ i: Int) {
        stripSelected = i
        for (n, l) in stripCells.enumerated() {
            l.backgroundColor = n == i ? accent : .clear
            l.textColor = n == i ? .white : Theme.text
        }
    }

    private func hideStrip(animated: Bool = true) {
        guard let v = strip else { return }
        strip = nil
        stripCells = []
        stripChoices = []
        guard animated else { v.removeFromSuperview(); return }
        UIView.animate(withDuration: 0.08, delay: 0, options: [.allowUserInteraction]) {
            v.alpha = 0
        } completion: { _ in v.removeFromSuperview() }
    }
}
#endif
