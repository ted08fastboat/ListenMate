import AppKit

/// 命令行自检入口（打包后的二进制同样支持）：
///   ListenMate --ocr-test <图片路径>
///   LM_API_KEY=sk-xxx ListenMate --chat-test <baseURL> <model> ["提示词"]
func runCLIIfNeeded() {
    let args = CommandLine.arguments

    if let i = args.firstIndex(of: "--ocr-test"), i + 1 < args.count {
        let path = args[i + 1]
        guard let img = NSImage(contentsOfFile: path),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            print("OCR_TEST_ERROR cannot load image: \(path)")
            exit(2)
        }
        do {
            let r = try OCREngine.recognize(cgImage: cg)
            print("OCR_TEST_BEGIN")
            print(r.text)
            print("OCR_TEST_END")
            exit(0)
        } catch {
            print("OCR_TEST_ERROR \(error)")
            exit(2)
        }
    }

    if let i = args.firstIndex(of: "--chat-test"), i + 2 < args.count {
        let base = args[i + 1]
        let model = args[i + 2]
        let key = ProcessInfo.processInfo.environment["LM_API_KEY"] ?? ""
        let prompt = i + 3 < args.count ? args[i + 3] : "只回复：OK"
        let cfg = LLMConfig(baseURL: base, apiKey: key, model: model)
        let sem = DispatchSemaphore(value: 0)
        Task {
            do {
                let reply = try await LLMClient.shared.chat(messages: [ChatMessage(role: "user", content: prompt)],
                                                            config: cfg,
                                                            maxTokens: 64)
                print("CHAT_TEST_OK: \(reply)")
            } catch {
                print("CHAT_TEST_ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
            }
            sem.signal()
        }
        sem.wait()
        exit(0)
    }

    // 自检：拉取模型列表。用法：ListenMate --models-test [baseURL apiKey]
    if let i = args.firstIndex(of: "--models-test") {
        var cfg = LLMConfig.current
        if i + 2 < args.count {
            cfg = LLMConfig(baseURL: args[i + 1], apiKey: args[i + 2], model: cfg.model)
        }
        let sem = DispatchSemaphore(value: 0)
        Task {
            do {
                let models = try await LLMClient.shared.listModels(config: cfg)
                print("MODELS_TEST_OK count=\(models.count) url=\(cfg.modelsURL?.absoluteString ?? "")")
                for m in models.prefix(40) { print("  \(m)") }
            } catch {
                print("MODELS_TEST_ERROR: \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)")
            }
            sem.signal()
        }
        sem.wait()
        exit(0)
    }

    // 自检：截取主屏并 OCR。用法：ListenMate --screen-test
    if args.contains("--screen-test") {
        final class Flag { var done = false }
        let flag = Flag()
        Task { @MainActor in
            do {
                guard let screen = NSScreen.main else { throw NSError(domain: "ListenMate", code: 1, userInfo: [NSLocalizedDescriptionKey: "no main screen"]) }
                let img = try await ScreenGrabber.capture(screen: screen)
                print("SCREEN_TEST_IMAGE \(img.width)x\(img.height)")
                let r = try OCREngine.recognize(cgImage: img)
                print("SCREEN_TEST_OCR_BEGIN")
                print(r.text)
                print("SCREEN_TEST_OCR_END")
            } catch {
                let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                print("SCREEN_TEST_ERROR: \(msg)")
            }
            flag.done = true
        }
        while !flag.done {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        exit(0)
    }

    // 自检：真实监听系统音频并转写 N 秒。用法：ListenMate --audio-test <秒数> [locale]
    if let i = args.firstIndex(of: "--audio-test"), i + 1 < args.count {
        let seconds = Double(args[i + 1]) ?? 10
        let locale = i + 2 < args.count ? args[i + 2] : "en-US"
        final class Flag { var done = false }
        let flag = Flag()
        Task { @MainActor in
            let tr = LiveTranscriber()
            tr.onFinal = { print("AUDIO_TEST_FINAL: \($0)"); fflush(stdout) }
            tr.onVolatile = { print("AUDIO_TEST_VOLATILE: \($0)"); fflush(stdout) }
            tr.onError = { print("AUDIO_TEST_ERROR: \($0)"); fflush(stdout) }
            let cap = SystemAudioCapture()
            cap.onAudio = { pcm in tr.ingest(pcm) }
            cap.onFailure = { print("AUDIO_TEST_CAPTURE_ERROR: \($0)"); fflush(stdout) }
            do {
                print("AUDIO_TEST_START locale=\(locale) seconds=\(seconds)"); fflush(stdout)
                try await tr.start(localeIdentifier: locale)
                try await cap.start()
                print("AUDIO_TEST_CAPTURING"); fflush(stdout)
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                await cap.stop()
                await tr.stop()
                try? await Task.sleep(nanoseconds: 600_000_000)
                print("AUDIO_TEST_DONE"); fflush(stdout)
            } catch {
                let msg = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                print("AUDIO_TEST_SETUP_ERROR: \(msg)"); fflush(stdout)
            }
            flag.done = true
        }
        while !flag.done {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        exit(0)
    }
}
