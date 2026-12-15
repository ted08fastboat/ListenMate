import AppKit
import Combine

@MainActor
final class MainViewController: NSViewController {
    private let state = AppState.shared
    private var cancellables = Set<AnyCancellable>()

    // 顶部
    private let statusDot = DotView(size: 8)
    private let pill = PillView()
    private let localePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private var pinButton: NSButton!
    private let bannerWrapper = NSView()
    private let banner = NSView()
    private let primaryButton = PrimaryButton(title: "", target: nil, action: nil)
    private let captureButton = PillButton(title: "", target: nil, action: nil)
    private let translateButton = PillButton(title: "", target: nil, action: nil)

    // 卡片
    private var transcriptTextView: NSTextView!
    private var answerTextView: NSTextView!
    private let answerTitleLabel = makeLabel("AI 解答", size: 12.5, weight: .semibold)
    private let aiModelLabel = makeLabel("", size: 10.5, color: Palette.textSecondary)
    private let spinner = NSProgressIndicator()
    private var redoButton: NSButton!
    private var copyAnswerButton: NSButton!

    // 底部
    private let footerDot = DotView(size: 6)
    private let footerLabel = makeLabel("", size: 11, color: Palette.textSecondary)

    private var settingsSheet: SettingsWindowController?
    private var lastTranscriptSignature = ""
    private var lastAnswerSignature = ""

    // MARK: - 生命周期

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 460, height: 780))
        root.wantsLayer = true
        root.layer?.backgroundColor = Palette.bg.cgColor
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildUI()

        state.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.render() }
            }
            .store(in: &cancellables)

        render()
    }

    // MARK: - 搭界面

    private func buildUI() {
        let header = makeHeader()
        _ = makeBanner()
        let controls = makeControls()

        let topStack = NSStackView(views: [header, bannerWrapper, controls])
        topStack.orientation = .vertical
        topStack.alignment = .leading
        topStack.spacing = 0
        topStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topStack)
        for child in [header, bannerWrapper, controls] {
            child.widthAnchor.constraint(equalTo: topStack.widthAnchor).isActive = true
        }

        let transcriptCard = makeTranscriptCard()
        let answerCard = makeAnswerCard()

        let middleStack = NSStackView(views: [transcriptCard, answerCard])
        middleStack.orientation = .vertical
        middleStack.alignment = .leading
        middleStack.distribution = .fillEqually
        middleStack.spacing = 10
        middleStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(middleStack)
        transcriptCard.widthAnchor.constraint(equalTo: middleStack.widthAnchor).isActive = true
        answerCard.widthAnchor.constraint(equalTo: middleStack.widthAnchor).isActive = true

        let footer = NSStackView(views: [footerDot, footerLabel])
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 6
        footer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(footer)

        NSLayoutConstraint.activate([
            topStack.topAnchor.constraint(equalTo: view.topAnchor),
            topStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            middleStack.topAnchor.constraint(equalTo: topStack.bottomAnchor, constant: 12),
            middleStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            middleStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            footer.topAnchor.constraint(equalTo: middleStack.bottomAnchor, constant: 8),
            footer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            footer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),


            transcriptCard.heightAnchor.constraint(greaterThanOrEqualToConstant: 150),
            answerCard.heightAnchor.constraint(greaterThanOrEqualToConstant: 190)
        ])
    }

    private func makeHeader() -> NSView {
        let header = NSView()
        header.translatesAutoresizingMaskIntoConstraints = false

        statusDot.set(color: NSColor(white: 1, alpha: 0.25), glow: false)
        let titleLabel = makeLabel("ListenMate", size: 15, weight: .semibold)
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        localePopup.translatesAutoresizingMaskIntoConstraints = false
        localePopup.addItems(withTitles: LocaleOption.all.map(\.name))
        localePopup.target = self
        localePopup.action = #selector(localeAction(_:))
        localePopup.font = NSFont.systemFont(ofSize: 12)
        localePopup.widthAnchor.constraint(equalToConstant: 126).isActive = true
        localePopup.toolTip = "识别语言"

        pinButton = makeIconButton("pin.fill", tooltip: "窗口置顶：开", action: #selector(togglePinAction))
        let gear = makeIconButton("gearshape.fill", tooltip: "设置（API Key / 模型）", action: #selector(openSettingsAction))

        let stack = NSStackView(views: [fixedSpacer(width: 70), statusDot, titleLabel, pill, spacerView(), localePopup, pinButton, gear])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: header.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -3)
        ])
        return header
    }

    private func makeBanner() -> NSView {
        // bannerWrapper 作为可折叠的外层，banner 本身带内边距
        bannerWrapper.translatesAutoresizingMaskIntoConstraints = false

        banner.translatesAutoresizingMaskIntoConstraints = false
        banner.wantsLayer = true
        banner.layer?.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.10).cgColor
        banner.layer?.cornerRadius = 10
        banner.layer?.borderWidth = 1
        banner.layer?.borderColor = NSColor.systemYellow.withAlphaComponent(0.25).cgColor

        let icon = NSImageView(image: symbolImage("exclamationmark.triangle.fill", size: 13, weight: .semibold) ?? NSImage())
        icon.contentTintColor = .systemYellow
        icon.translatesAutoresizingMaskIntoConstraints = false

        let title = makeLabel("需要「屏幕与系统音频录制」权限", size: 12, weight: .semibold)
        title.maximumNumberOfLines = 1
        title.setContentCompressionResistancePriority(.required, for: .horizontal)
        let sub = makeLabel("打开开关后点「重启」。若开关已开仍提示未授权：用列表下方「−」删掉旧的 ListenMate 条目，再点「去授权」重新添加。", size: 11, color: Palette.textSecondary)
        sub.maximumNumberOfLines = 0
        sub.preferredMaxLayoutWidth = 225
        let texts = NSStackView(views: [title, sub])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2
        texts.translatesAutoresizingMaskIntoConstraints = false

        let grantButton = NSButton(title: "去授权", target: self, action: #selector(grantAction))
        grantButton.bezelStyle = .rounded
        grantButton.controlSize = .small
        grantButton.translatesAutoresizingMaskIntoConstraints = false
        let relaunchButton = NSButton(title: "重启", target: self, action: #selector(relaunchAction))
        relaunchButton.bezelStyle = .rounded
        relaunchButton.controlSize = .small
        relaunchButton.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [icon, texts, spacerView(), grantButton, relaunchButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        banner.addSubview(stack)

        bannerWrapper.addSubview(banner)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: banner.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: banner.trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: banner.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: banner.bottomAnchor, constant: -9),

            banner.leadingAnchor.constraint(equalTo: bannerWrapper.leadingAnchor, constant: 16),
            banner.trailingAnchor.constraint(equalTo: bannerWrapper.trailingAnchor, constant: -16),
            banner.topAnchor.constraint(equalTo: bannerWrapper.topAnchor, constant: 10),
            banner.bottomAnchor.constraint(equalTo: bannerWrapper.bottomAnchor)
        ])
        return bannerWrapper
    }

    private func makeControls() -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false

        primaryButton.target = self
        primaryButton.action = #selector(toggleListeningAction)
        primaryButton.isBordered = false
        primaryButton.wantsLayer = true
        primaryButton.layer?.cornerRadius = 9
        primaryButton.translatesAutoresizingMaskIntoConstraints = false
        primaryButton.imagePosition = .imageLeading
        primaryButton.imageHugsTitle = true
        primaryButton.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        primaryButton.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        configurePillButton(captureButton, icon: "viewfinder", title: "截图答题", hint: "⌥⌘A", action: #selector(captureAction))
        configurePillButton(translateButton, icon: "character.book.closed", title: "翻译", hint: nil, action: #selector(translateAction))

        let stack = NSStackView(views: [primaryButton, captureButton, translateButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        stack.distribution = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            primaryButton.heightAnchor.constraint(equalToConstant: 34)
        ])
        return container
    }

    private func makeTranscriptCard() -> CardView {
        let card = CardView()

        let icon = NSImageView(image: symbolImage("waveform", size: 12, weight: .semibold) ?? NSImage())
        icon.contentTintColor = Palette.accent
        icon.translatesAutoresizingMaskIntoConstraints = false
        let title = makeLabel("听力原文", size: 12.5, weight: .semibold)
        title.setContentCompressionResistancePriority(.required, for: .horizontal)

        let copyButton = makeIconButton("doc.on.doc", tooltip: "复制原文", action: #selector(copyTranscriptAction))
        let clearButton = makeIconButton("trash", tooltip: "清空", action: #selector(clearTranscriptAction))

        let head = NSStackView(views: [icon, title, spacerView(), copyButton, clearButton])
        head.orientation = .horizontal
        head.alignment = .centerY
        head.spacing = 6
        head.translatesAutoresizingMaskIntoConstraints = false

        let sep = SeparatorView()
        let (scroll, textView) = makeTextView()
        transcriptTextView = textView

        card.addSubview(head)
        card.addSubview(sep)
        card.addSubview(scroll)

        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),
            head.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            head.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            head.heightAnchor.constraint(equalToConstant: 22),

            sep.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 8),
            sep.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: card.trailingAnchor),

            scroll.topAnchor.constraint(equalTo: sep.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])
        return card
    }

    private func makeAnswerCard() -> CardView {
        let card = CardView()

        let icon = NSImageView(image: symbolImage("sparkles", size: 12, weight: .semibold) ?? NSImage())
        icon.contentTintColor = Palette.accent
        icon.translatesAutoresizingMaskIntoConstraints = false
        answerTitleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        aiModelLabel.maximumNumberOfLines = 1
        aiModelLabel.lineBreakMode = .byTruncatingTail
        aiModelLabel.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(250), for: .horizontal)

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false

        redoButton = makeIconButton("arrow.clockwise", tooltip: "重做 / 重新框选", action: #selector(redoAction))
        copyAnswerButton = makeIconButton("doc.on.doc", tooltip: "复制", action: #selector(copyAnswerAction))

        let head = NSStackView(views: [icon, answerTitleLabel, aiModelLabel, spacerView(), spinner, redoButton, copyAnswerButton])
        head.orientation = .horizontal
        head.alignment = .centerY
        head.spacing = 6
        head.translatesAutoresizingMaskIntoConstraints = false

        let sep = SeparatorView()
        let (scroll, textView) = makeTextView()
        answerTextView = textView

        card.addSubview(head)
        card.addSubview(sep)
        card.addSubview(scroll)

        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: card.topAnchor, constant: 9),
            head.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            head.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
            head.heightAnchor.constraint(equalToConstant: 22),

            sep.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 8),
            sep.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: card.trailingAnchor),

            scroll.topAnchor.constraint(equalTo: sep.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: card.bottomAnchor)
        ])
        return card
    }

    // MARK: - 控件配置

    private func makeIconButton(_ symbol: String, tooltip: String, action: Selector) -> NSButton {
        let b = NSButton(title: "", target: self, action: action)
        b.isBordered = false
        b.image = symbolImage(symbol, size: 11.5, weight: .medium)
        b.contentTintColor = Palette.textSecondary
        b.toolTip = tooltip
        b.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            b.widthAnchor.constraint(equalToConstant: 24),
            b.heightAnchor.constraint(equalToConstant: 22)
        ])
        return b
    }

    private func configurePillButton(_ button: PillButton, icon: String, title: String, hint: String?, action: Selector) {
        button.target = self
        button.action = action
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor(white: 1, alpha: 0.07).cgColor
        button.layer?.cornerRadius = 9
        button.image = symbolImage(icon, size: 12, weight: .semibold)
        button.imagePosition = .imageLeading
        button.imageHugsTitle = true
        button.contentTintColor = Palette.textPrimary
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setContentHuggingPriority(.required, for: .horizontal)

        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let attr = NSMutableAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: Palette.textPrimary,
            .paragraphStyle: para
        ])
        if let hint {
            attr.append(NSAttributedString(string: " " + hint, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium),
                .foregroundColor: Palette.textSecondary,
                .paragraphStyle: para
            ]))
        }
        button.attributedTitle = attr
    }

    private func configurePrimaryButton(title: String, symbol: String) {
        let listening = state.isListening
        let fg = listening ? NSColor.white : NSColor(red: 0.03, green: 0.13, blue: 0.12, alpha: 1)
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let attr = NSAttributedString(string: " " + title, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: fg,
            .paragraphStyle: para
        ])
        primaryButton.attributedTitle = attr
        primaryButton.image = symbolImage(symbol, size: 11, weight: .bold)
        primaryButton.contentTintColor = fg
        primaryButton.layer?.backgroundColor = (listening ? Palette.danger.withAlphaComponent(0.86) : Palette.accent).cgColor
        primaryButton.invalidateIntrinsicContentSize()
    }

    // MARK: - 渲染

    private func render() {
        // 头部
        let dotColor: NSColor
        if state.isListening {
            dotColor = Palette.danger
        } else if state.isStarting {
            dotColor = Palette.accent
        } else {
            dotColor = NSColor(white: 1, alpha: 0.25)
        }
        statusDot.set(color: dotColor, glow: state.isListening || state.isStarting)

        if state.isListening {
            pill.set("旁听中", color: Palette.accent)
        } else if state.isStarting {
            pill.set("启动中", color: Palette.accent)
        } else {
            pill.set("待机", color: Palette.textSecondary)
        }

        if let idx = LocaleOption.all.firstIndex(where: { $0.id == state.localeID }), localePopup.indexOfSelectedItem != idx {
            localePopup.selectItem(at: idx)
        }

        // 窗口置顶
        view.window?.level = state.alwaysOnTop ? .floating : .normal
        pinButton.image = symbolImage(state.alwaysOnTop ? "pin.fill" : "pin", size: 11.5, weight: .medium)
        pinButton.contentTintColor = state.alwaysOnTop ? Palette.accent : Palette.textSecondary
        pinButton.toolTip = state.alwaysOnTop ? "窗口已置顶（点击取消置顶）" : "窗口未置顶（点击置顶）"

        // 权限横幅
        bannerWrapper.isHidden = state.permissionGranted

        // 按钮
        let title = state.isListening ? "停止旁听" : (state.isStarting ? "启动中…" : "开始旁听")
        let symbol = state.isListening ? "stop.fill" : "play.fill"
        configurePrimaryButton(title: title, symbol: symbol)
        primaryButton.isEnabled = !state.isStarting
        primaryButton.alphaValue = state.isStarting ? 0.75 : 1

        let canTranslate = !(state.lines.isEmpty && state.volatileText.isEmpty)
        translateButton.isEnabled = canTranslate
        translateButton.alphaValue = canTranslate ? 1 : 0.4

        // 原文
        let tSig = "\(state.lines.count)|\(state.lines.last?.id.uuidString ?? "")|\(state.volatileText)|\(state.isListening)"
        if tSig != lastTranscriptSignature {
            lastTranscriptSignature = tSig
            let attr: NSAttributedString
            if state.lines.isEmpty && state.volatileText.isEmpty {
                attr = placeholderText(state.isListening ? "正在聆听… 播放听力音频后，原文会逐句出现在这里。"
                                                         : "点击「开始旁听」，再播放听力音频，这里会实时显示英文原文。",
                                       detail: "转写由本机语音模型完成，音频不会上传；只有答题 / 翻译时才把文字发给大模型。")
            } else {
                attr = transcriptAttributed()
            }
            transcriptTextView.textStorage?.setAttributedString(attr)
            transcriptTextView.scrollToEndOfDocument(nil)
        }

        // AI 卡片
        answerTitleLabel.stringValue = state.aiTitle
        let busy = state.aiPhase == .recognizing || state.aiPhase == .thinking
        let finished = state.aiPhase == .done
        if finished {
            let note = state.aiContextNote
            aiModelLabel.stringValue = note.isEmpty ? LLMConfig.current.model : "\(note) · \(LLMConfig.current.model)"
            aiModelLabel.textColor = note.contains("未附带") ? .systemOrange : Palette.textSecondary
        } else {
            aiModelLabel.stringValue = ""
        }
        aiModelLabel.isHidden = !finished
        if busy { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        spinner.isHidden = !busy
        redoButton.isHidden = !(finished || state.aiPhase == .failed)
        copyAnswerButton.isHidden = !finished

        let model = LLMConfig.current.model
        let aSig = "\(state.aiPhase)|\(state.aiTitle)|\(state.aiText.hashValue)|\(state.aiError.hashValue)|\(state.ocrText.hashValue)|\(model)|\(state.aiContextNote)|\(state.aiTitle == "AI 译文")"
        if aSig != lastAnswerSignature {
            lastAnswerSignature = aSig
            answerTextView.textStorage?.setAttributedString(answerAttributed())
            answerTextView.scrollRangeToVisible(NSRange(location: 0, length: 0))
        }

        // 底部状态
        footerLabel.stringValue = state.statusText
        switch state.statusKind {
        case .info: footerDot.set(color: NSColor(white: 1, alpha: 0.35), glow: false)
        case .ok: footerDot.set(color: Palette.accent, glow: false)
        case .warn: footerDot.set(color: .systemYellow, glow: false)
        case .error: footerDot.set(color: Palette.danger, glow: true)
        }
    }

    // MARK: - 文本拼装

    private func paragraph(_ spacing: CGFloat = 4) -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = spacing
        return p
    }

    private func placeholderText(_ text: String, detail: String? = nil) -> NSAttributedString {
        let para = paragraph()
        let s = NSMutableAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 12.5),
            .foregroundColor: Palette.textSecondary,
            .paragraphStyle: para
        ])
        if let detail {
            s.append(NSAttributedString(string: "\n\n" + detail, attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: Palette.textSecondary.withAlphaComponent(0.7),
                .paragraphStyle: para
            ]))
        }
        return s
    }

    private func transcriptAttributed() -> NSAttributedString {
        let result = NSMutableAttributedString()
        let para = paragraph(3)
        let timeFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        let textFont = NSFont.systemFont(ofSize: 13.5)

        for (i, line) in state.lines.enumerated() {
            if i > 0 { result.append(NSAttributedString(string: "\n")) }
            result.append(NSAttributedString(string: "\(line.time)  ", attributes: [
                .font: timeFont,
                .foregroundColor: Palette.accent.withAlphaComponent(0.75)
            ]))
            result.append(NSAttributedString(string: line.text, attributes: [
                .font: textFont,
                .foregroundColor: Palette.textPrimary,
                .paragraphStyle: para
            ]))
        }

        if !state.volatileText.isEmpty {
            if result.length > 0 { result.append(NSAttributedString(string: "\n\n")) }
            result.append(NSAttributedString(string: "···  ", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular),
                .foregroundColor: Palette.textSecondary
            ]))
            result.append(NSAttributedString(string: state.volatileText, attributes: [
                .font: NSFont.systemFont(ofSize: 13.5),
                .foregroundColor: Palette.textSecondary,
                .obliqueness: 0.18,
                .paragraphStyle: para
            ]))
        }
        return result
    }

    private func answerAttributed() -> NSAttributedString {
        let para = paragraph(4)

        switch state.aiPhase {
        case .idle:
            let s = NSMutableAttributedString()
            let font = NSFont.systemFont(ofSize: 12.5)
            func add(_ text: String, _ color: NSColor) {
                s.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: para]))
            }
            add("按 ⌥⌘A（或点「截图答题」），拖动框选屏幕上的题目。\n\n", Palette.textSecondary)
            add("AI 会结合上面的听力原文作答，并给出原文依据和中文解析。\n\n", Palette.textSecondary)
            add("提示：听力还在播放时先框选，原文越完整，答案越准。", Palette.textSecondary.withAlphaComponent(0.7))
            return s

        case .recognizing:
            return placeholderText("正在截屏识别题目…")

        case .thinking:
            return placeholderText("AI 正在作答…")

        case .failed:
            let s = NSMutableAttributedString()
            s.append(NSAttributedString(string: state.aiError, attributes: [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: Palette.danger,
                .paragraphStyle: para
            ]))
            let hint = state.aiTitle == "AI 译文" ? "点右上角 ↻ 重试。" : "按 ⌥⌘A 或点右上角 ↻ 重新框选。"
            s.append(NSAttributedString(string: "\n\n" + hint, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: Palette.textSecondary,
                .paragraphStyle: para
            ]))
            return s

        case .done:
            let base = NSFont.systemFont(ofSize: 13.5)
            let result = NSMutableAttributedString()
            result.append(richText(state.aiText, baseFont: base, color: Palette.textPrimary, paragraphStyle: para))
            if !state.ocrText.isEmpty {
                result.append(NSAttributedString(string: "\n\n—— 识别到的题目文字 ——\n", attributes: [
                    .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
                    .foregroundColor: Palette.textSecondary,
                    .paragraphStyle: para
                ]))
                result.append(NSAttributedString(string: state.ocrText + "\n", attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
                    .foregroundColor: Palette.textSecondary.withAlphaComponent(0.85),
                    .paragraphStyle: para
                ]))
            }
            return result
        }
    }

    // MARK: - 动作

    @objc private func toggleListeningAction() { state.toggleListening() }
    @objc private func captureAction() { state.captureAndAnswer() }
    @objc private func translateAction() { state.translateTranscript() }
    @objc private func copyTranscriptAction() { state.copyTranscript() }
    @objc private func clearTranscriptAction() { state.clearTranscript() }
    @objc private func redoAction() { state.redoAI() }
    @objc private func togglePinAction() { state.alwaysOnTop.toggle() }

    @objc private func copyAnswerAction() {
        guard !state.aiText.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(state.aiText, forType: .string)
    }

    @objc private func grantAction() {
        state.requestScreenPermission()
        state.openScreenRecordingSettings()
    }

    @objc private func relaunchAction() { state.relaunch() }

    @objc private func localeAction(_ sender: NSPopUpButton) {
        let idx = sender.indexOfSelectedItem
        guard idx >= 0, idx < LocaleOption.all.count else { return }
        let id = LocaleOption.all[idx].id
        guard state.localeID != id else { return }
        state.localeID = id
        state.localeChanged()
    }

    @objc private func openSettingsAction() {
        guard settingsSheet == nil, let parent = view.window else { return }
        let controller = SettingsWindowController(state: state)
        controller.onClose = { [weak self] in self?.settingsSheet = nil }
        settingsSheet = controller
        if let sheet = controller.window {
            parent.beginSheet(sheet, completionHandler: nil)
        }
    }
}
