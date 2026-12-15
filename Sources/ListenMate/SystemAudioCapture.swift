import Foundation
import ScreenCaptureKit
import AVFoundation
import CoreMedia

enum AudioCaptureError: LocalizedError {
    case noDisplay

    var errorDescription: String? {
        switch self {
        case .noDisplay: return "没有找到显示器，无法监听系统音频。"
        }
    }
}

/// 用 ScreenCaptureKit 捕获整个系统的输出音频（排除本应用自己的声音）。
final class SystemAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    /// 在音频队列上回调，格式固定为 48kHz / 双声道 / Float32 非交错。
    var onAudio: ((AVAudioPCMBuffer) -> Void)?
    var onFailure: ((String) -> Void)?

    private var stream: SCStream?
    private let audioQueue = DispatchQueue(label: "com.listenmate.audio", qos: .userInteractive)
    private let videoQueue = DispatchQueue(label: "com.listenmate.video", qos: .utility)
    private(set) var isRunning = false

    static let captureFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                             sampleRate: 48000,
                                             channels: 2,
                                             interleaved: false)!

    private static var loggedFormat = false

    func start() async throws {
        await stop()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw AudioCaptureError.noDisplay }
        let ownApps = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])

        let cfg = SCStreamConfiguration()
        // 视频流只是为了满足 SCStream 的约束，尺寸和帧率压到最低
        cfg.width = 64
        cfg.height = 36
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.queueDepth = 1
        cfg.showsCursor = false
        // 音频
        cfg.capturesAudio = true
        cfg.excludesCurrentProcessAudio = true
        cfg.sampleRate = 48000
        cfg.channelCount = 2
        cfg.captureMicrophone = false

        let stream = SCStream(filter: filter, configuration: cfg, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: videoQueue)
        try await stream.startCapture()
        self.stream = stream
        isRunning = true
        Log.write("system audio capture started")
    }

    func stop() async {
        guard let stream else { return }
        self.stream = nil
        isRunning = false
        do {
            try await stream.stopCapture()
        } catch {
            Log.write("stopCapture error: \(error.localizedDescription)")
        }
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .audio else { return }
        guard sampleBuffer.isValid, let pcm = Self.makePCMBuffer(from: sampleBuffer) else { return }
        onAudio?(pcm)
    }

    // MARK: - SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        isRunning = false
        Log.write("SCStream stopped with error: \(error.localizedDescription)")
        onFailure?("系统音频采集中断：\(error.localizedDescription)")
    }

    // MARK: - CMSampleBuffer -> AVAudioPCMBuffer

    private static func makePCMBuffer(from sampleBuffer: CMSampleBuffer) -> AVAudioPCMBuffer? {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else { return nil }

        if !loggedFormat {
            loggedFormat = true
            let asbd = asbdPtr.pointee
            Log.write("capture audio format: rate=\(asbd.mSampleRate) ch=\(asbd.mChannelsPerFrame) bits=\(asbd.mBitsPerChannel) flags=\(asbd.mFormatFlags) bytesPerFrame=\(asbd.mBytesPerFrame)")
        }

        let frameCount = AVAudioFrameCount(CMSampleBufferGetNumSamples(sampleBuffer))
        guard frameCount > 0 else { return nil }
        guard let pcm = AVAudioPCMBuffer(pcmFormat: captureFormat, frameCapacity: frameCount) else { return nil }
        pcm.frameLength = frameCount

        let channels = Int(captureFormat.channelCount)
        let ablSize = MemoryLayout<AudioBufferList>.size + (channels - 1) * MemoryLayout<AudioBuffer>.size
        let raw = UnsafeMutableRawPointer.allocate(byteCount: ablSize, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        let abl = raw.bindMemory(to: AudioBufferList.self, capacity: 1)

        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: abl,
            bufferListSize: ablSize,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return nil }

        let buffers = UnsafeMutableAudioBufferListPointer(abl)
        guard let dst = pcm.floatChannelData else { return nil }

        if buffers.count == channels {
            // 非交错：每个 buffer 一个声道
            let bytes = Int(frameCount) * MemoryLayout<Float>.size
            for i in 0..<channels {
                guard let src = buffers[i].mData else { continue }
                memcpy(dst[i], src, min(Int(buffers[i].mDataByteSize), bytes))
            }
            return pcm
        } else if buffers.count == 1, let src = buffers[0].mData {
            // 交错：直接整块拷贝到第 0 声道起始地址
            let bytes = Int(frameCount) * channels * MemoryLayout<Float>.size
            memcpy(dst[0], src, min(Int(buffers[0].mDataByteSize), bytes))
            return pcm
        }
        return nil
    }
}
