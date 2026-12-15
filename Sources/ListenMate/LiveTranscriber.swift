import Foundation
import Speech
import AVFoundation

/// 用系统自带的 SpeechAnalyzer / SpeechTranscriber 做本地实时转写（macOS 26+）。
/// 音频不离开本机。
final class LiveTranscriber: @unchecked Sendable {
    /// 以下回调都在主线程调用。
    var onFinal: ((String) -> Void)?
    var onVolatile: ((String) -> Void)?
    var onError: ((String) -> Void)?

    private var analyzer: SpeechAnalyzer?
    private var module: SpeechTranscriber?
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var feedTask: Task<Void, Never>?

    private let lock = NSLock()
    private var converter: AVAudioConverter?
    private var targetFormat: AVAudioFormat?

    enum TranscriberError: LocalizedError {
        case unavailable
        case unsupportedLocale(String)
        case noFormat

        var errorDescription: String? {
            switch self {
            case .unavailable: return "此设备不支持系统自带的实时语音转写。"
            case .unsupportedLocale(let l): return "系统语音模型暂不支持该语言：\(l)"
            case .noFormat: return "无法准备转写所需的音频格式。"
            }
        }
    }

    // MARK: - 启动

    func start(localeIdentifier: String) async throws {
        await stop()

        guard SpeechTranscriber.isAvailable else { throw TranscriberError.unavailable }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeIdentifier)) else {
            throw TranscriberError.unsupportedLocale(localeIdentifier)
        }

        let module = SpeechTranscriber(locale: locale,
                                      transcriptionOptions: [],
                                      reportingOptions: [.volatileResults],
                                      attributeOptions: [.audioTimeRange])

        // 首次使用某种语言时需要下载本机语音模型
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            Log.write("downloading speech asset for \(locale.identifier)…")
            try await request.downloadAndInstall()
            Log.write("speech asset installed for \(locale.identifier)")
        }

        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]),
              let conv = AVAudioConverter(from: SystemAudioCapture.captureFormat, to: format) else {
            throw TranscriberError.noFormat
        }

        let (stream, cont) = AsyncStream<AnalyzerInput>.makeStream()
        let analyzer = SpeechAnalyzer(modules: [module])

        lock.lock()
        self.converter = conv
        self.targetFormat = format
        self.continuation = cont
        lock.unlock()

        self.module = module
        self.analyzer = analyzer

        // 消费识别结果
        resultsTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                for try await result in module.results {
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    if result.isFinal {
                        if !text.isEmpty {
                            DispatchQueue.main.async { self?.onFinal?(text) }
                        }
                    } else {
                        DispatchQueue.main.async { self?.onVolatile?(text) }
                    }
                }
                Log.write("results sequence finished")
            } catch {
                let msg = error.localizedDescription
                Log.write("results error: \(msg)")
                DispatchQueue.main.async { self?.onError?("转写中断：\(msg)") }
            }
        }

        // 启动分析器（放到独立任务里，避免阻塞调用方）
        feedTask = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                try await analyzer.start(inputSequence: stream)
                Log.write("analyzer.start returned")
            } catch {
                let msg = error.localizedDescription
                Log.write("analyzer start error: \(msg)")
                DispatchQueue.main.async { self?.onError?("启动转写失败：\(msg)") }
            }
        }

        Log.write("transcriber ready locale=\(locale.identifier) target=\(format.sampleRate)Hz/\(format.channelCount)ch")
    }

    // MARK: - 喂音频（在音频队列调用）

    func ingest(_ pcm: AVAudioPCMBuffer) {
        lock.lock()
        let conv = converter
        let fmt = targetFormat
        let cont = continuation
        lock.unlock()
        guard let conv, let fmt, let cont else { return }

        let ratio = fmt.sampleRate / pcm.format.sampleRate
        let capacity = AVAudioFrameCount((Double(pcm.frameLength) * ratio).rounded(.up)) + 512
        guard let out = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: capacity) else { return }

        var supplied = false
        var convError: NSError?
        let status = conv.convert(to: out, error: &convError) { _, outStatus in
            if supplied {
                outStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            outStatus.pointee = .haveData
            return pcm
        }
        if let convError {
            Log.write("audio convert error: \(convError.localizedDescription)")
            return
        }
        if out.frameLength > 0, status == .haveData || status == .inputRanDry {
            cont.yield(AnalyzerInput(buffer: out))
        }
    }

    // MARK: - 停止

    func stop() async {
        lock.lock()
        let cont = continuation
        continuation = nil
        converter = nil
        targetFormat = nil
        lock.unlock()

        guard analyzer != nil || cont != nil else { return }

        let analyzer = self.analyzer
        self.analyzer = nil
        self.module = nil
        let results = resultsTask
        resultsTask = nil
        let feed = feedTask
        feedTask = nil

        cont?.finish()
        if let analyzer {
            do {
                try await analyzer.finalizeAndFinishThroughEndOfInput()
            } catch {
                Log.write("finalize error: \(error.localizedDescription)")
            }
        }
        feed?.cancel()
        // 给最后几条 final 结果一点时间送达，再取消结果任务
        if let results {
            Task.detached {
                try? await Task.sleep(nanoseconds: 400_000_000)
                results.cancel()
            }
        }
        DispatchQueue.main.async { [weak self] in self?.onVolatile?("") }
    }
}
