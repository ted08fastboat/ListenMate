import AppKit
import Combine

@MainActor
final class SettingsWindowController: NSWindowController, NSComboBoxDelegate, NSTextFieldDelegate {
    struct Preset {
        let id: String
        let name: String
        let url: String
        let model: String
        let note: String
    }

    static let presets: [Preset] = [
        Preset(id: "deepseek", name: "DeepSeek", url: "https://api.deepseek.com/v1", model: "deepseek-chat", note: "国内直连，性价比高"),
        Preset(id: "qwen", name: "通义千问（阿里云百炼）", url: "https://dashscope.aliyuncs.com/compatible-mode/v1", model: "qwen-plus", note: "国内直连"),
        Preset(id: "openai", name: "OpenAI", url: "https://api.openai.com/v1", model: "gpt-4o-mini", note: "需可访问海外网络"),
        Preset(id: "ollama", name: "Ollama（本地模型）", url: "http://localhost:11434/v1", model: "qwen2.5:7b", note: "完全离线，无需 Key"),
        Preset(id: "custom", name: "自定义", url: "", model: "", note: "任意 OpenAI 兼容接口")
    ]

    private let state: AppState
    var onClose: (() -> Void)?

    private let presetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private var baseURLField = NSTextField()
    private var apiKeyField = NSSecureTextField()
    private let modelCombo = NSComboBox(frame: .zero)
    private var refreshModelsButton = NSButton()
    private var testButton = NSButton()
    private let testLabel = makeLabel("", size: 11.5, color: Palette.textSecondary)
    private let includeCheckbox = NSButton(checkboxWithTitle: "答题时把实时听力原文一起发给模型作为作答依据", target: nil, action: nil)
    private let pinCheckbox = NSButton(checkboxWithTitle: "窗口始终置顶（悬浮在其他应用窗口上方）", target: nil, action: nil)
    private let permLabel = makeLabel("", size: 12.5)
    private var isTesting = false
    private var isFetchingModels = false
    private var modelFetchWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()

    init(state: AppState) {
        self.state = state
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 580, height: 540),
                         styleMask: [.titled, .closable],
                         backing: .buffered,
                         defer: false)
        w.title = "ListenMate 设置"
        w.isReleasedWhenClosed = false
        w.backgroundColor = Palette.bg
        w.appearance = NSAppearance(named: .darkAqua)
        super.init(window: w)
        buildUI()
        loadValues()
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - 界面

    private func field(_ placeholder: String, mono: Bool = false) -> NSTextField {
        let f = NSTextField()
        f.translatesAutoresizingMaskIntoConstraints = false
        f.placeholderString = placeholder
        f.font = mono ? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
                      : NSFont.systemFont(ofSize: 12.5)
        f.isBezeled = true
        f.bezelStyle = .roundedBezel
        f.delegate = self
        f.widthAnchor.constraint(equalToConstant: 340).isActive = true
        return f
    }

    private func row(_ title: String, _ control: NSView) -> NSStackView {
        let label = makeLabel(title, size: 12, color: Palette.textSecondary)
        label.widthAnchor.constraint(equalToConstant: 92).isActive = true
        label.setContentHuggingPriority(.required, for: .horizontal)
        let s = NSStackView(views: [label, control])
        s.orientation = .horizontal
        s.alignment = .centerY
        s.spacing = 10
        s.translatesAutoresizingMaskIntoConstraints = false
        return s
    }

    private func sectionLabel(_ text: String) -> NSTextField {
        let l = makeLabel(text, size: 11.5, weight: .semibold, color: Palette.textSecondary)
        return l
    }

    private func buildUI() {
        guard let window else { return }
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 580, height: 540))
        root.wantsLayer = true
        root.layer?.backgroundColor = Palette.bg.cgColor
        window.contentView = root

        // 标题行
        let titleLabel = makeLabel("设置", size: 15, weight: .semibold)
        let doneButton = NSButton(title: "完成", target: self, action: #selector(doneAction))
        doneButton.bezelStyle = .rounded
        doneButton.keyEquivalent = "\r"
        doneButton.translatesAutoresizingMaskIntoConstraints = false
        let titleRow = NSStackView(views: [titleLabel, spacerView(), doneButton])
        titleRow.orientation = .horizontal
        titleRow.alignment = .centerY
        titleRow.translatesAutoresizingMaskIntoConstraints = false

        // 表单控件
        presetPopup.translatesAutoresizingMaskIntoConstraints = false
        presetPopup.addItems(withTitles: Self.presets.map(\.name))
        presetPopup.font = NSFont.systemFont(ofSize: 12.5)
        presetPopup.target = self
        presetPopup.action = #selector(presetChanged)
        presetPopup.widthAnchor.constraint(equalToConstant: 340).isActive = true

        baseURLField = field("https://api.deepseek.com/v1", mono: true)
        apiKeyField = NSSecureTextField()
        apiKeyField.translatesAutoresizingMaskIntoConstraints = false
        apiKeyField.placeholderString = "sk-…（Ollama 可留空）"
        apiKeyField.font = NSFont.systemFont(ofSize: 12.5)
        apiKeyField.isBezeled = true
        apiKeyField.bezelStyle = .roundedBezel
        apiKeyField.delegate = self
        apiKeyField.widthAnchor.constraint(equalToConstant: 340).isActive = true

        // 模型：可从服务商拉取的模型列表里选，也可手动输入
        modelCombo.translatesAutoresizingMaskIntoConstraints = false
        modelCombo.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        modelCombo.placeholderString = "选择或输入模型名"
        modelCombo.isEditable = true
        modelCombo.completes = true
        modelCombo.numberOfVisibleItems = 14
        modelCombo.delegate = self
        modelCombo.target = self
        modelCombo.action = #selector(modelSelectedAction)
        modelCombo.toolTip = "下拉选择服务商返回的模型列表，也可以直接输入模型名"
        modelCombo.widthAnchor.constraint(equalToConstant: 262).isActive = true

        refreshModelsButton = NSButton(title: "刷新列表", target: self, action: #selector(refreshModelsAction))
        refreshModelsButton.bezelStyle = .rounded
        refreshModelsButton.controlSize = .small
        refreshModelsButton.translatesAutoresizingMaskIntoConstraints = false
        refreshModelsButton.toolTip = "从服务商的 /models 接口重新获取可用模型"
        let modelRow = NSStackView(views: [modelCombo, refreshModelsButton])
        modelRow.orientation = .horizontal
        modelRow.alignment = .centerY
        modelRow.spacing = 8
        modelRow.translatesAutoresizingMaskIntoConstraints = false

        testButton = NSButton(title: "测试连接", target: self, action: #selector(testAction))
        testButton.bezelStyle = .rounded
        testButton.translatesAutoresizingMaskIntoConstraints = false
        testLabel.maximumNumberOfLines = 2
        testLabel.lineBreakMode = .byWordWrapping
        testLabel.preferredMaxLayoutWidth = 360
        let testRow = NSStackView(views: [testButton, testLabel])
        testRow.orientation = .horizontal
        testRow.alignment = .centerY
        testRow.spacing = 10
        testRow.translatesAutoresizingMaskIntoConstraints = false

        let note = makeLabel("API Key 只保存在本机偏好设置里。答题时会把「听力原文 + 题目文字」发给你配置的模型服务；音频本身只在本机转写，不会上传。",
                             size: 11, color: Palette.textSecondary)
        note.maximumNumberOfLines = 3
        note.preferredMaxLayoutWidth = 510

        includeCheckbox.target = self
        includeCheckbox.action = #selector(checkboxChanged)
        includeCheckbox.font = NSFont.systemFont(ofSize: 12.5)
        includeCheckbox.translatesAutoresizingMaskIntoConstraints = false

        pinCheckbox.target = self
        pinCheckbox.action = #selector(pinChanged)
        pinCheckbox.font = NSFont.systemFont(ofSize: 12.5)
        pinCheckbox.translatesAutoresizingMaskIntoConstraints = false

        // 快捷键与权限
        let shortcutRow = NSStackView(views: [makeLabel("截图答题", size: 12.5), spacerView(), ChipView(text: "⌥⌘A")])
        shortcutRow.orientation = .horizontal
        shortcutRow.alignment = .centerY
        shortcutRow.translatesAutoresizingMaskIntoConstraints = false

        let openSettingsButton = NSButton(title: "系统设置", target: self, action: #selector(openSystemSettingsAction))
        openSettingsButton.bezelStyle = .rounded
        openSettingsButton.controlSize = .small
        let relaunchButton = NSButton(title: "重启应用", target: self, action: #selector(relaunchAction))
        relaunchButton.bezelStyle = .rounded
        relaunchButton.controlSize = .small
        let permRow = NSStackView(views: [permLabel, spacerView(), openSettingsButton, relaunchButton])
        permRow.orientation = .horizontal
        permRow.alignment = .centerY
        permRow.spacing = 8
        permRow.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [
            titleRow,
            sectionLabel("大模型服务（OpenAI 兼容接口）"),
            row("服务商预设", presetPopup),
            row("Base URL", baseURLField),
            row("API Key", apiKeyField),
            row("模型", modelRow),
            testRow,
            note,
            SeparatorView(),
            sectionLabel("答题与窗口"),
            includeCheckbox,
            pinCheckbox,
            SeparatorView(),
            sectionLabel("快捷键与权限"),
            shortcutRow,
            permRow
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -22),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -18),
            titleRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            testRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            note.widthAnchor.constraint(equalToConstant: 510),
            shortcutRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            permRow.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    // MARK: - 数据

    private func loadValues() {
        let d = UserDefaults.standard
        baseURLField.stringValue = d.string(forKey: DefaultsKey.baseURL) ?? LLMConfig.defaultBaseURL
        apiKeyField.stringValue = d.string(forKey: DefaultsKey.apiKey) ?? ""

        let savedModel = (d.string(forKey: DefaultsKey.model) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let model = savedModel.isEmpty ? LLMConfig.defaultModel : savedModel
        modelCombo.removeAllItems()
        modelCombo.addItem(withObjectValue: model)
        modelCombo.stringValue = model

        // 笔记：若此前没有保存过该偏好，显式写入默认值 true，避免被误读为关闭
        if d.object(forKey: DefaultsKey.includeTranscript) == nil {
            d.set(true, forKey: DefaultsKey.includeTranscript)
        }
        includeCheckbox.state = ((d.object(forKey: DefaultsKey.includeTranscript) as? Bool) ?? true) ? .on : .off
        pinCheckbox.state = state.alwaysOnTop ? .on : .off

        if let p = Self.presets.first(where: { $0.id != "custom" && $0.url == baseURLField.stringValue }),
           let idx = Self.presets.firstIndex(where: { $0.id == p.id }) {
            presetPopup.selectItem(at: idx)
            testLabel.stringValue = p.note
        } else {
            presetPopup.selectItem(at: Self.presets.count - 1)
            testLabel.stringValue = "任意 OpenAI 兼容接口"
        }
        refreshPermissionUI()
        state.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshPermissionUI() }
            }
            .store(in: &cancellables)

        // 打开面板时自动拉取一次模型列表
        refreshModels(silent: true)
    }

    private func refreshPermissionUI() {
        let ok = state.permissionGranted
        permLabel.stringValue = ok ? "屏幕与系统音频录制权限：已授权 ✓" : "屏幕与系统音频录制权限：未授权"
        permLabel.textColor = ok ? Palette.accent : .systemYellow
        permLabel.toolTip = ok ? "" : "若系统设置里开关已开仍显示未授权：点列表下方「−」删掉旧的 ListenMate 条目，再点「系统设置」旁边的按钮重新授权，最后点「重启应用」。"
    }

    private func saveFields() {
        let d = UserDefaults.standard
        d.set(baseURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: DefaultsKey.baseURL)
        d.set(apiKeyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: DefaultsKey.apiKey)
        let model = modelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        d.set(model.isEmpty ? LLMConfig.defaultModel : model, forKey: DefaultsKey.model)
        state.notifySettingsChanged()
    }

    private func configFromFields() -> LLMConfig {
        let base = baseURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = apiKeyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = modelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return LLMConfig(baseURL: base.isEmpty ? LLMConfig.defaultBaseURL : base,
                         apiKey: key,
                         model: model.isEmpty ? LLMConfig.defaultModel : model)
    }

    // MARK: - 模型列表

    private func refreshModels(silent: Bool) {
        modelFetchWork?.cancel()
        let cfg = configFromFields()
        guard cfg.modelsURL != nil else { return }
        guard cfg.isConfigured else {
            if !silent {
                testLabel.stringValue = "填写 API Key（或使用本地 Ollama 地址）后会自动拉取模型列表"
                testLabel.textColor = .systemOrange
            }
            return
        }
        guard !isFetchingModels else { return }
        isFetchingModels = true
        refreshModelsButton.isEnabled = false
        if !silent {
            testLabel.stringValue = "正在获取模型列表…"
            testLabel.textColor = Palette.textSecondary
        }

        Task { @MainActor in
            do {
                let models = try await LLMClient.shared.listModels(config: cfg)
                // 若这期间用户已经切换了服务商地址，丢弃旧结果
                if self.configFromFields().baseURL == cfg.baseURL {
                    self.applyModels(models, current: self.modelCombo.stringValue)
                    self.testLabel.stringValue = "已获取 \(models.count) 个模型，可下拉选择"
                    self.testLabel.textColor = Palette.textSecondary
                }
                Log.write("models fetched: \(models.count) from \(cfg.modelsURL?.absoluteString ?? "")")
            } catch {
                Log.write("models fetch failed: \(error.localizedDescription)")
                if !silent {
                    let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    self.testLabel.stringValue = "获取模型列表失败：\(msg)（可直接手动输入模型名）"
                    self.testLabel.textColor = .systemOrange
                }
            }
            self.isFetchingModels = false
            self.refreshModelsButton.isEnabled = true
        }
    }

    private func applyModels(_ models: [String], current: String) {
        let cur = current.trimmingCharacters(in: .whitespacesAndNewlines)
        modelCombo.removeAllItems()
        modelCombo.addItems(withObjectValues: models)
        if !cur.isEmpty && !models.contains(cur) {
            modelCombo.insertItem(withObjectValue: cur, at: 0)
        }
        modelCombo.stringValue = cur.isEmpty ? (models.first ?? LLMConfig.defaultModel) : cur
    }

    private func scheduleModelsRefresh() {
        modelFetchWork?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.refreshModels(silent: true) }
        }
        modelFetchWork = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }

    // MARK: - 动作

    @objc private func presetChanged() {
        let idx = presetPopup.indexOfSelectedItem
        guard idx >= 0, idx < Self.presets.count else { return }
        let p = Self.presets[idx]
        guard p.id != "custom" else {
            testLabel.stringValue = p.note
            testLabel.textColor = Palette.textSecondary
            return
        }
        baseURLField.stringValue = p.url
        modelCombo.removeAllItems()
        modelCombo.addItem(withObjectValue: p.model)
        modelCombo.stringValue = p.model
        testLabel.stringValue = p.note
        testLabel.textColor = Palette.textSecondary
        saveFields()
        refreshModels(silent: true)
    }

    @objc private func modelSelectedAction() {
        saveFields()
        syncPresetSelection()
    }

    func controlTextDidChange(_ obj: Notification) {
        saveFields()
        let edited = obj.object as? NSView
        if edited === baseURLField || edited === apiKeyField {
            scheduleModelsRefresh()
        }
        if edited === baseURLField || edited === modelCombo {
            syncPresetSelection()
        }
    }

    /// 手动改动地址或模型后，如果不是预设值则切到「自定义」。
    private func syncPresetSelection() {
        let url = baseURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = modelCombo.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched = Self.presets.firstIndex(where: { $0.id != "custom" && $0.url == url && $0.model == model })
        if presetPopup.indexOfSelectedItem != (matched ?? (Self.presets.count - 1)) {
            presetPopup.selectItem(at: matched ?? (Self.presets.count - 1))
        }
    }

    @objc private func checkboxChanged() {
        UserDefaults.standard.set(includeCheckbox.state == .on, forKey: DefaultsKey.includeTranscript)
        state.notifySettingsChanged()
    }

    @objc private func pinChanged() {
        state.alwaysOnTop = (pinCheckbox.state == .on)
    }

    @objc private func refreshModelsAction() {
        saveFields()
        refreshModels(silent: false)
    }

    @objc private func testAction() {
        guard !isTesting else { return }
        saveFields()
        let cfg = LLMConfig.current
        guard cfg.isConfigured else {
            testLabel.stringValue = "请先填写 API Key，或使用本地 Ollama 地址"
            testLabel.textColor = .systemOrange
            return
        }
        isTesting = true
        testButton.isEnabled = false
        testButton.title = "测试中…"
        testLabel.stringValue = "正在请求模型…"
        testLabel.textColor = Palette.textSecondary

        Task { @MainActor in
            do {
                let messages = [ChatMessage(role: "user", content: "只回复 OK")]
                let reply = try await LLMClient.shared.chat(messages: messages, config: cfg, maxTokens: 8)
                Log.write("settings test ok: \(reply)")
                testLabel.stringValue = "连接成功 ✓"
                testLabel.textColor = Palette.accent
            } catch {
                let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                testLabel.stringValue = msg
                testLabel.textColor = .systemOrange
            }
            isTesting = false
            testButton.isEnabled = true
            testButton.title = "测试连接"
        }
    }

    @objc private func openSystemSettingsAction() {
        state.requestScreenPermission()
        state.openScreenRecordingSettings()
    }

    @objc private func relaunchAction() {
        state.relaunch()
    }

    @objc private func doneAction() {
        modelFetchWork?.cancel()
        saveFields()
        if let window, let parent = window.sheetParent {
            parent.endSheet(window)
        } else {
            window?.close()
        }
        onClose?()
    }
}
