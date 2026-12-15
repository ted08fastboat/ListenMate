import AppKit
import Combine

struct TranscriptLine: Identifiable, Equatable {
    let id = UUID()
    let time: String
    let text: String
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    enum StatusKind { case info, ok, warn, error }
    enum AnswerPhase: Equatable { case idle, recognizing, thinking, done, failed }
    enum AIMode { case answer, translate }

    // MARK: - 状态

    @Published var isStarting = false
    @Published var isListening = false
    @Published var lines: [TranscriptLine] = []
    @Published var volatileText: String = ""
    @Published var statusText: String = "就绪 · 点击「开始旁听」，再播放听力音频"
    @Published var statusKind: StatusKind = .info

    @Published var aiTitle: String = "AI 解答"
    @Published var aiPhase: AnswerPhase = .idle
    @Published var aiText: String = ""
    @Published var aiError: String = ""
    @Published var ocrText: String = ""
    /// 本次作答实际随请求发送的原文情况，显示在 AI 卡片标题栏，便于确认"到底发没发原文"。
    @Published var aiContextNote: String = ""
    @Published var showingSettings = false
    @Published var permissionGranted = CGPreflightScreenCaptureAccess()

    @Published var alwaysOnTop: Bool {
        didSet {
            UserDefaults.standard.set(alwaysOnTop, forKey: DefaultsKey.alwaysOnTop)
        }
    }

    @Published var localeID: String {
        didSet { UserDefaults.standard.set(localeID, forKey: DefaultsKey.locale) }
    }

    private var lastMode: AIMode = .answer
    private var transcriber: LiveTranscriber?
    private var capture: SystemAudioCapture?
    private var listenStart: Date?
    private var isSelecting = false
    private var sessionID = UUID()
    private var cancellables = Set<AnyCancellable>()

    // MARK: - 初始化

    private init() {
        localeID = UserDefaults.standard.string(forKey: DefaultsKey.locale) ?? "en-US"
        // 默认置顶；用户关掉后记住选择
        alwaysOnTop = (UserDefaults.standard.object(forKey: DefaultsKey.alwaysOnTop) as? Bool) ?? true

        NotificationCenter.default.publisher(for: .captureQuestion)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.captureAndAnswer() }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshPermission() }
            }
            .store(in: &cancellables)
    }

    // MARK: - 权限

    func refreshPermission() {
        let ok = CGPreflightScreenCaptureAccess()
        if ok != permissionGranted {
            Log.write("screen permission changed: \(permissionGranted) -> \(ok)")
        }
        permissionGranted = ok
    }

    func requestScreenPermission() {
        let before = CGPreflightScreenCaptureAccess()
        if !before {
            _ = CGRequestScreenCaptureAccess()
        }
        refreshPermission()
        Log.write("requestScreenPermission: preflightBefore=\(before) after=\(permissionGranted)")
        if !permissionGranted {
            setStatus("未获得屏幕录制权限：请到「系统设置 → 隐私与安全性 → 录屏与系统录音」打开 ListenMate 开关；若开关本来已开仍不生效，请先用列表下方的「−」删除旧的 ListenMate 条目，再回到这里点「去授权」重新添加，最后点「重启」。", .warn)
        }
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-n", path]
        try? p.run()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
    }

    // MARK: - 旁听控制

    func toggleListening() {
        if isListening {
            stopListening()
        } else if !isStarting {
            startListening()
        }
    }

    func startListening() {
        guard !isListening, !isStarting else { return }
        refreshPermission()
        if !permissionGranted {
            requestScreenPermission()
            guard permissionGranted else { return }
        }

        isStarting = true
        let myID = UUID()
        sessionID = myID
        setStatus("正在启动旁听（首次使用某种语言时需下载本机语音模型）…", .info)

        let tr = LiveTranscriber()
        tr.onFinal = { [weak self] text in
            MainActor.assumeIsolated { self?.appendFinal(text) }
        }
        tr.onVolatile = { [weak self] text in
            MainActor.assumeIsolated { self?.volatileText = text }
        }
        tr.onError = { [weak self] msg in
            MainActor.assumeIsolated { self?.handleEngineError(msg) }
        }

        let cap = SystemAudioCapture()
        cap.onAudio = { pcm in tr.ingest(pcm) }
        cap.onFailure = { [weak self] msg in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.handleEngineError(msg) }
            }
        }

        transcriber = tr
        capture = cap
        let chosenLocale = localeID

        Task { @MainActor in
            do {
                try await tr.start(localeIdentifier: chosenLocale)
                guard sessionID == myID else { await cap.stop(); await tr.stop(); return }
                try await cap.start()
                guard sessionID == myID else { await cap.stop(); await tr.stop(); return }
                listenStart = Date()
                isStarting = false
                isListening = true
                setStatus("正在旁听系统声音 · 实时转写中", .ok)
                Log.write("listening started")
            } catch {
                Log.write("startListening failed: \(error.localizedDescription)")
                await cap.stop()
                await tr.stop()
                guard sessionID == myID else { return }
                transcriber = nil
                capture = nil
                isStarting = false
                isListening = false
                setStatus(friendly(error), .error)
            }
        }
    }

    func stopListening() {
        guard isListening, !isStarting else { return }
        sessionID = UUID()
        isListening = false
        volatileText = ""
        setStatus("正在停止…", .info)
        let cap = capture
        let tr = transcriber
        capture = nil
        transcriber = nil
        Task { @MainActor in
            await cap?.stop()
            await tr?.stop()
            setStatus("已停止旁听", .info)
            Log.write("listening stopped")
        }
    }

    /// 切换识别语言时，如果正在旁听则用新语言重启。
    func localeChanged() {
        guard isListening || isStarting else { return }
        sessionID = UUID()
        let cap = capture
        let tr = transcriber
        capture = nil
        transcriber = nil
        isListening = false
        isStarting = false
        volatileText = ""
        Task { @MainActor in
            await cap?.stop()
            await tr?.stop()
            startListening()
        }
    }

    private func appendFinal(_ text: String) {
        let elapsed = listenStart.map { Date().timeIntervalSince($0) } ?? 0
        let stamp = String(format: "%02d:%02d", Int(elapsed) / 60, Int(elapsed) % 60)
        lines.append(TranscriptLine(time: stamp, text: text))
        if lines.count > 800 { lines.removeFirst(lines.count - 800) }
        volatileText = ""
    }

    private func handleEngineError(_ msg: String) {
        Log.write("engine error: \(msg)")
        if isListening || isStarting {
            sessionID = UUID()
            let cap = capture
            let tr = transcriber
            capture = nil
            transcriber = nil
            isListening = false
            isStarting = false
            volatileText = ""
            Task { await cap?.stop(); await tr?.stop() }
        }
        setStatus(msg, .error)
    }

    // MARK: - 原文操作

    /// 取出要发给模型的原文。返回 (文本, 总字数, 是否因过长被截断)。
    /// 完整一场听力测试原文约 6k~12k 字符，上限放到 24000，基本可整场带上；
    /// 只有超出时才保留最近部分（越新的内容对当前题目越相关）。
    private func transcriptContext() -> (text: String, total: Int, truncated: Bool) {
        let full = (lines.map(\.text) + (volatileText.isEmpty ? [] : [volatileText])).joined(separator: " ")
        let total = full.count
        let limit = 24000
        if total <= limit { return (full, total, false) }
        return (String(full.suffix(limit)), total, true)
    }

    private var includeTranscript: Bool {
        (UserDefaults.standard.object(forKey: DefaultsKey.includeTranscript) as? Bool) ?? true
    }

    func copyTranscript() {
        let text = (lines.map(\.text) + (volatileText.isEmpty ? [] : [volatileText])).joined(separator: "\n")
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        setStatus("已复制原文到剪贴板", .ok)
    }

    func clearTranscript() {
        lines.removeAll()
        volatileText = ""
        setStatus("已清空原文", .info)
    }

    // MARK: - 截屏答题

    func captureAndAnswer() {
        guard !isSelecting else { return }
        guard LLMConfig.current.isConfigured else {
            showingSettings = true
            setStatus("请先在设置里填写 API Key（本地 Ollama 可留空）", .warn)
            return
        }
        refreshPermission()
        guard permissionGranted else {
            requestScreenPermission()
            return
        }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }

        isSelecting = true
        setStatus("拖动鼠标框选屏幕上的题目（Esc 取消）", .info)
        RegionSelectionController.shared.begin(on: screen) { [weak self] rect in
            Task { @MainActor in
                guard let self else { return }
                self.isSelecting = false
                if let rect {
                    self.runAnswer(rect: rect, screen: screen)
                } else {
                    self.setStatus("已取消框选", .info)
                }
            }
        }
    }

    private func runAnswer(rect: CGRect, screen: NSScreen) {
        lastMode = .answer
        aiTitle = "AI 解答"
        aiPhase = .recognizing
        aiText = ""
        aiError = ""
        ocrText = ""
        aiContextNote = ""
        setStatus("正在截屏识别题目…", .info)

        Task { @MainActor in
            do {
                let full = try await ScreenGrabber.capture(screen: screen)
                let cropped = ScreenGrabber.crop(image: full, globalRect: rect, screen: screen)
                let ocr = try OCREngine.recognize(cgImage: cropped)
                let text = ocr.text.trimmingCharacters(in: .whitespacesAndNewlines)
                self.ocrText = text
                Log.write("OCR result (\(text.count) chars):\n\(text)")

                guard text.count >= 4 else {
                    self.aiPhase = .failed
                    self.aiError = "没有从框选区域识别到文字，请重新框选（尽量只框住题干和选项）。"
                    self.setStatus("未识别到题目文字", .warn)
                    return
                }

                self.aiPhase = .thinking
                self.setStatus("AI 正在作答…", .info)

                let include = self.includeTranscript
                let ctx = self.transcriptContext()
                var transcript = include ? ctx.text : ""
                if include && ctx.truncated && !transcript.isEmpty {
                    transcript = "（原文共 \(ctx.total) 字，较长，以下为最近 \(transcript.count) 字，更早内容已省略）\n" + transcript
                }
                // 明确记录本次请求到底带了什么，方便在日志和界面上核对
                if !include {
                    self.aiContextNote = "未附带原文（设置里已关闭）"
                } else if transcript.isEmpty {
                    self.aiContextNote = "暂无原文可附带"
                } else if ctx.truncated {
                    self.aiContextNote = "原文 \(ctx.total) 字（截取最近 \(ctx.text.count) 字）"
                } else {
                    self.aiContextNote = "附带原文 \(ctx.total) 字"
                }
                Log.write("answer request: includeTranscript=\(include) transcriptChars=\(transcript.count) totalTranscriptChars=\(ctx.total) truncated=\(ctx.truncated) questionChars=\(text.count) model=\(LLMConfig.current.model)")

                let messages = [
                    ChatMessage(role: "system", content: Prompts.answerSystem),
                    ChatMessage(role: "user", content: Prompts.answerUser(question: text, transcript: transcript))
                ]
                let reply = try await LLMClient.shared.chat(messages: messages, config: LLMConfig.current)
                self.aiText = reply
                self.aiPhase = .done
                self.setStatus("作答完成 · 可按 ⌥⌘A 继续框选下一题", .ok)
            } catch {
                Log.write("runAnswer error: \(error.localizedDescription)")
                self.aiPhase = .failed
                self.aiError = self.friendly(error)
                self.setStatus("作答失败：\(self.friendly(error))", .error)
            }
        }
    }

    /// 仅供自动化自检：跳过框选，直接截取整个主屏并进入答题流程。
    func debugCaptureFullScreen() {
        guard let screen = NSScreen.main else { return }
        runAnswer(rect: screen.frame, screen: screen)
    }

    func redoAI() {
        switch lastMode {
        case .answer: captureAndAnswer()
        case .translate: translateTranscript()
        }
    }

    // MARK: - AI 翻译原文

    func translateTranscript() {
        let ctx = transcriptContext()
        let transcript = ctx.text
        guard transcript.trimmingCharacters(in: .whitespacesAndNewlines).count >= 8 else {
            setStatus("还没有可翻译的听力原文", .warn)
            return
        }
        guard LLMConfig.current.isConfigured else {
            showingSettings = true
            setStatus("请先在设置里填写 API Key（本地 Ollama 可留空）", .warn)
            return
        }
        lastMode = .translate
        aiTitle = "AI 译文"
        aiPhase = .thinking
        aiText = ""
        aiError = ""
        aiContextNote = ctx.truncated ? "原文 \(ctx.total) 字（取最近 \(transcript.count) 字）" : "原文 \(ctx.total) 字"
        setStatus("AI 正在翻译原文…", .info)

        Task { @MainActor in
            do {
                let messages = [
                    ChatMessage(role: "system", content: Prompts.translateSystem),
                    ChatMessage(role: "user", content: transcript)
                ]
                let reply = try await LLMClient.shared.chat(messages: messages, config: LLMConfig.current)
                self.aiText = reply
                self.aiPhase = .done
                self.setStatus("翻译完成", .ok)
            } catch {
                Log.write("translate error: \(error.localizedDescription)")
                self.aiPhase = .failed
                self.aiError = self.friendly(error)
                self.setStatus("翻译失败：\(self.friendly(error))", .error)
            }
        }
    }

    // MARK: - 工具

    /// 设置面板修改了 API Key / 模型后，通知界面刷新显示。
    func notifySettingsChanged() {
        objectWillChange.send()
    }

    private func setStatus(_ text: String, _ kind: StatusKind) {
        statusText = text
        statusKind = kind
    }

    private func friendly(_ error: Error) -> String {
        if let localized = error as? LocalizedError, let desc = localized.errorDescription, !desc.isEmpty {
            return desc
        }
        return error.localizedDescription
    }
}
