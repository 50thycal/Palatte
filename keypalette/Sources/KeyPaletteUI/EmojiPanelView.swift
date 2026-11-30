#if canImport(UIKit)
import UIKit
import KeyPaletteCore

/// The emoji keyboard: a sideways-scrolling grid of every emoji (recently used first,
/// then the system keyboard's categories), and a strip below with ABC, a button per
/// category, and delete. It replaces the key rows while the emoji layer is showing.
final class EmojiPanelView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var onEmoji: ((String) -> Void)?
    var onBackspace: (() -> Void)?
    var onLetters: (() -> Void)?

    private struct Section {
        let icon: String
        let title: String
        let emoji: [String]
    }

    private var sections: [Section] = []
    private let grid: UICollectionView
    private let strip = UIStackView()
    private var categoryButtons: [UIButton] = []
    private var repeatTimer: Timer?

    /// Icons for the strip, by category name (as in the data).
    private static let icons: [String: String] = [
        "Smileys & Emotion": "😀", "People & Body": "👋", "Animals & Nature": "🐻",
        "Food & Drink": "🍔", "Activities": "⚽️", "Travel & Places": "🚗",
        "Objects": "💡", "Symbols": "❤️", "Flags": "🏳️",
    ]

    override init(frame: CGRect) {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: frame)
        grid.backgroundColor = .clear
        grid.showsHorizontalScrollIndicator = false
        grid.dataSource = self
        grid.delegate = self
        grid.register(EmojiCell.self, forCellWithReuseIdentifier: EmojiCell.id)
        addSubview(grid)

        strip.axis = .horizontal
        strip.distribution = .fillEqually
        addSubview(strip)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Fill the panel: recents (if any) first, then every category.
    func show(index: EmojiIndex, recents: [String]) {
        var list: [Section] = []
        if !recents.isEmpty { list.append(Section(icon: "🕘", title: "Recents", emoji: recents)) }
        for c in index.categories {
            list.append(Section(icon: Self.icons[c.name] ?? "•", title: c.name, emoji: c.emoji))
        }
        sections = list
        rebuildStrip()
        grid.reloadData()
        grid.setContentOffset(.zero, animated: false)
    }

    private func rebuildStrip() {
        strip.arrangedSubviews.forEach { $0.removeFromSuperview() }
        categoryButtons = []
        let abc = stripButton("ABC", font: .systemFont(ofSize: 15, weight: .semibold))
        abc.accessibilityLabel = "Letters"
        abc.addTarget(self, action: #selector(tapLetters), for: .touchUpInside)
        strip.addArrangedSubview(abc)
        for (i, s) in sections.enumerated() {
            let b = stripButton(s.icon, font: .systemFont(ofSize: 18))
            b.tag = i
            b.accessibilityLabel = s.title
            b.addTarget(self, action: #selector(tapCategory(_:)), for: .touchUpInside)
            strip.addArrangedSubview(b)
            categoryButtons.append(b)
        }
        let del = stripButton("⌫", font: .systemFont(ofSize: 18))
        del.accessibilityLabel = "Delete"
        del.addTarget(self, action: #selector(deleteDown), for: .touchDown)
        del.addTarget(self, action: #selector(deleteUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        strip.addArrangedSubview(del)
        highlight(0)
    }

    private func stripButton(_ title: String, font: UIFont) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = font
        b.setTitleColor(Theme.text, for: .normal)
        return b
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let stripH: CGFloat = min(36, bounds.height * 0.22)
        grid.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - stripH)
        strip.frame = CGRect(x: 0, y: bounds.height - stripH, width: bounds.width, height: stripH)
        grid.collectionViewLayout.invalidateLayout()
    }

    // MARK: Grid

    func numberOfSections(in collectionView: UICollectionView) -> Int { sections.count }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        sections[section].emoji.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: EmojiCell.id, for: indexPath) as! EmojiCell
        cell.label.text = sections[indexPath.section].emoji[indexPath.item]
        return cell
    }

    /// Four rows of emoji in the grid's height, square cells: big enough to hit easily.
    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let side = floor(collectionView.bounds.height / 4)
        return CGSize(width: max(side, 44), height: max(side, 44))
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                        insetForSectionAt section: Int) -> UIEdgeInsets {
        UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        UIDevice.current.playInputClick()
        onEmoji?(sections[indexPath.section].emoji[indexPath.item])
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // Highlight the category on screen
        let probe = CGPoint(x: scrollView.contentOffset.x + 8, y: scrollView.bounds.height / 2)
        if let ip = grid.indexPathForItem(at: probe) { highlight(ip.section) }
    }

    private func highlight(_ section: Int) {
        for (i, b) in categoryButtons.enumerated() {
            b.alpha = i == section ? 1 : 0.45
        }
    }

    // MARK: Strip

    @objc private func tapLetters() {
        UIDevice.current.playInputClick()
        onLetters?()
    }

    @objc private func tapCategory(_ sender: UIButton) {
        guard sender.tag < sections.count, !sections[sender.tag].emoji.isEmpty else { return }
        UIDevice.current.playInputClick()
        grid.scrollToItem(at: IndexPath(item: 0, section: sender.tag), at: .left, animated: false)
        highlight(sender.tag)
    }

    @objc private func deleteDown() {
        UIDevice.current.playInputClick()
        onBackspace?()
        repeatTimer?.invalidate()
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self] _ in
            self?.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                self?.onBackspace?()
            }
        }
    }

    @objc private func deleteUp() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }
}

private final class EmojiCell: UICollectionViewCell {
    static let id = "emoji"
    let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 38)
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        contentView.addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = contentView.bounds.insetBy(dx: 1, dy: 1)
    }

    override var isHighlighted: Bool {
        didSet { contentView.backgroundColor = isHighlighted ? Theme.keyDown : .clear }
    }
}
#endif
