import AppKit

// MARK: - 配色

enum Palette {
    static let bg = NSColor(red: 0.075, green: 0.084, blue: 0.104, alpha: 1)
    static let card = NSColor(white: 1, alpha: 0.045)
    static let cardStroke = NSColor(white: 1, alpha: 0.08)
    static let accent = NSColor(red: 0.36, green: 0.85, blue: 0.76, alpha: 1)
    static let danger = NSColor(red: 1.0, green: 0.42, blue: 0.38, alpha: 1)
    static let textPrimary = NSColor(white: 1, alpha: 0.92)
    static let textSecondary = NSColor(white: 1, alpha: 0.55)
    static let separator = NSColor(white: 1, alpha: 0.06)
}

// MARK: - 工厂方法

func makeLabel(_ text: String,
               size: CGFloat,
               weight: NSFont.Weight = .regular,
               color: NSColor = Palette.textPrimary,
               mono: Bool = false) -> NSTextField {
    let l = NSTextField(labelWithString: text)
    l.font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
                  : NSFont.systemFont(ofSize: size, weight: weight)
    l.textColor = color
    l.lineBreakMode = .byWordWrapping
    l.maximumNumberOfLines = 0
    l.isSelectable = false
    l.drawsBackground = false
    l.isBezeled = false
    l.isEditable = false
    l.translatesAutoresizingMaskIntoConstraints = false
    return l
}

func symbolImage(_ name: String, size: CGFloat, weight: NSFont.Weight = .semibold) -> NSImage? {
    let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg)
}

func spacerView() -> NSView {
    let v = NSView()
    v.translatesAutoresizingMaskIntoConstraints = false
    v.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
    v.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)
    v.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
    v.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .vertical)
    return v
}

func fixedSpacer(width: CGFloat) -> NSView {
    let v = NSView()
    v.translatesAutoresizingMaskIntoConstraints = false
    v.widthAnchor.constraint(equalToConstant: width).isActive = true
    return v
}

// MARK: - 小组件

final class DotView: NSView {
    init(size: CGFloat) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = size / 2
        widthAnchor.constraint(equalToConstant: size).isActive = true
        heightAnchor.constraint(equalToConstant: size).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(color: NSColor, glow: Bool) {
        layer?.backgroundColor = color.cgColor
        layer?.shadowColor = color.cgColor
        layer?.shadowOpacity = glow ? 0.9 : 0
        layer?.shadowRadius = 4
        layer?.shadowOffset = .zero
        layer?.masksToBounds = false
    }
}

final class ChipView: NSView {
    init(text: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 1, alpha: 0.08).cgColor
        layer?.cornerRadius = 5
        let l = makeLabel(text, size: 12, weight: .medium, color: Palette.textPrimary, mono: true)
        l.maximumNumberOfLines = 1
        l.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(l)
        NSLayoutConstraint.activate([
            l.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            l.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            l.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            l.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

final class PillView: NSView {
    private let label: NSTextField

    init() {
        label = makeLabel("", size: 11, weight: .medium, color: Palette.textSecondary)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 1, alpha: 0.06).cgColor
        layer?.cornerRadius = 9
        label.maximumNumberOfLines = 1
        label.lineBreakMode = .byClipping
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2)
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(_ text: String, color: NSColor) {
        label.stringValue = text
        label.textColor = color
    }
}

final class CardView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = Palette.card.cgColor
        layer?.cornerRadius = 12
        layer?.borderWidth = 1
        layer?.borderColor = Palette.cardStroke.cgColor
        layer?.masksToBounds = true
        setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)
    }

    required init?(coder: NSCoder) { fatalError() }
}

final class SeparatorView: NSView {
    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = Palette.separator.cgColor
        heightAnchor.constraint(equalToConstant: 1).isActive = true
    }

    required init?(coder: NSCoder) { fatalError() }
}

final class PillButton: NSButton {
    override var intrinsicContentSize: NSSize {
        let s = super.intrinsicContentSize
        return NSSize(width: s.width + 24, height: 34)
    }
}

final class PrimaryButton: NSButton {
    override var intrinsicContentSize: NSSize {
        let s = super.intrinsicContentSize
        return NSSize(width: s.width + 40, height: 34)
    }
}

// MARK: - 文本视图

func makeTextView() -> (NSScrollView, NSTextView) {
    let scroll = NSScrollView()
    scroll.translatesAutoresizingMaskIntoConstraints = false
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.borderType = .noBorder
    scroll.scrollerStyle = .overlay

    let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
    tv.isEditable = false
    tv.isSelectable = true
    tv.drawsBackground = false
    tv.textColor = Palette.textPrimary
    tv.font = NSFont.systemFont(ofSize: 13.5)
    tv.isRichText = true
    tv.isVerticallyResizable = true
    tv.isHorizontallyResizable = false
    tv.autoresizingMask = [.width]
    tv.minSize = NSSize(width: 0, height: 0)
    tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    tv.textContainerInset = NSSize(width: 12, height: 10)
    tv.textContainer?.lineFragmentPadding = 0
    tv.textContainer?.widthTracksTextView = true

    scroll.documentView = tv
    return (scroll, tv)
}

/// 把 `**加粗**` 标记转成带样式的富文本。
func richText(_ source: String,
              baseFont: NSFont,
              color: NSColor,
              paragraphStyle: NSParagraphStyle) -> NSAttributedString {
    let result = NSMutableAttributedString()
    let parts = source.components(separatedBy: "**")
    for (index, part) in parts.enumerated() where !part.isEmpty {
        let bold = index % 2 == 1
        let font = bold
            ? NSFont.systemFont(ofSize: baseFont.pointSize, weight: .semibold)
            : baseFont
        result.append(NSAttributedString(string: part, attributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle
        ]))
    }
    return result
}
