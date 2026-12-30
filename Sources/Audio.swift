import Foundation
import AVFoundation
import Speech

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

#if !EXTERNAL_ONLY
@available(macOS 26.0, *)
final class Feed: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let stream = AsyncThrowingStream<AnalyzerInput, Error>.makeStream(bufferingPolicy: .bufferingOldest(500))
    let queue = DispatchQueue(label: "com.achabuild.achamic.capture", qos: .userInitiated)
    let session = AVCaptureSession()
    let format: AVAudioFormat
    var converter: AVAudioConverter?
    var observation: NSObjectProtocol?
    var lastTime = Date.distantPast
    var lastSound: Date?
    var quiet: () -> Void = {}
    var display: (Double) -> Void = { _ in }
    init(_ format: AVAudioFormat) { self.format = format }

    func start(_ device: AVCaptureDevice) throws {
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureAudioDataOutput()
        guard session.canAddInput(input) else { throw Failure("无法打开此音频输入，请更换设备") }
        session.addInput(input)
        guard session.canAddOutput(output) else { throw Failure("音频输出不可用") }
        output.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(output)
        observation = NotificationCenter.default.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] _ in
            self?.stream.continuation.finish(throwing: Failure("收音中断，请重新连接麦克风"))
        }
        session.startRunning()
        guard session.isRunning else { throw Failure("无法启动收音，请检查设备或麦克风权限") }
    }

    func end() {
        if let observation { NotificationCenter.default.removeObserver(observation) }
        stream.continuation.finish()
        if session.isRunning { session.stopRunning() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        do {
            guard let description = CMSampleBufferGetFormatDescription(sampleBuffer),
                  let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description), let source = AVAudioFormat(streamDescription: asbd),
                  let pcm = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(sampleBuffer.numSamples))
            else { throw Failure("麦克风音频格式不支持") }
            pcm.frameLength = pcm.frameCapacity
            let result = CMSampleBufferCopyPCMDataIntoAudioBufferList(sampleBuffer, at: 0, frameCount: Int32(pcm.frameLength), into: pcm.mutableAudioBufferList)
            guard result == noErr else { throw Failure("音频读取错误 \(result)") }
            try push(pcm)
        } catch { stream.continuation.finish(throwing: error) }
    }

    func push(_ pcm: AVAudioPCMBuffer) throws {
        if converter?.inputFormat != pcm.format {
            converter = AVAudioConverter(from: pcm.format, to: format)
            converter?.downmix = true
        }
        let count = AVAudioFrameCount(ceil(Double(pcm.frameLength) * format.sampleRate / pcm.format.sampleRate)) + 64
        guard let converter, let dst = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { throw Failure("音频转换不可用") }
        var used = false
        var error: NSError?
        let result = converter.convert(to: dst, error: &error) { _, status in
            if used { status.pointee = .noDataNow; return nil }
            used = true
            status.pointee = .haveData
            return pcm
        }
        if let error { throw error }
        if result == .error { throw Failure("音频转换失败") }
        guard dst.frameLength > 0 else { return }
        if Date().timeIntervalSince(lastTime) > 0.06 {
            lastTime = Date()
            let n = Int(dst.frameLength)
            var peak: Double = 0
            if let p = dst.int16ChannelData?[0] {
                for i in 0..<n { peak = max(peak, abs(Double(p[i])) / 32768) }
            } else if let p = dst.floatChannelData?[0] {
                for i in 0..<n { peak = max(peak, abs(Double(p[i]))) }
            }
            if peak > 0.016 {
                lastSound = Date()
            } else if let previous = lastSound, Date().timeIntervalSince(previous) > 0.68 {
                lastSound = nil
                quiet()
            }
            display(min(1, sqrt(peak) * 1.6))
        }
        if case .dropped = stream.continuation.yield(AnalyzerInput(buffer: dst)) {
            throw Failure("识别速度跟不上收音，已暂停以免漏字")
        }
    }
}

enum Recognition {
    static var isSupported: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    static func run(device: AVCaptureDevice,
                    meter: @escaping (Double) -> Void = { _ in },
                    onFlush: @escaping (@escaping () -> Void) -> Void = { _ in },
                    ready: @escaping () -> Void = {},
                    hear: @escaping (String, Bool) -> Void) async throws {
        guard #available(macOS 26.0, *) else {
            throw Failure("本机离线引擎需要 macOS 26 及以上，请切换到外部语音输入模式")
        }
        let st = SpeechTranscriber(locale: Locale(identifier: "zh_CN"), preset: .progressiveTranscription)
        guard await SpeechTranscriber.installedLocales.contains(Locale(identifier: "zh_CN")),
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [st])
        else { throw Failure("请在系统听写设置中添加普通话") }
        let analyzer = SpeechAnalyzer(modules: [st])
        try await analyzer.prepareToAnalyze(in: format)
        let feed = Feed(format)
        feed.display = meter
        let flushNow: () -> Void = {
            Task { try? await analyzer.finalize(through: nil) }
        }
        feed.quiet = flushNow
        onFlush(flushNow)
        defer { feed.end() }
        try Task.checkCancellation()
        try feed.start(device)
        ready()
        let results = Task {
            do {
                for try await result in st.results {
                    hear(String(result.text.characters), result.isFinal)
                }
            } catch { feed.stream.continuation.finish(throwing: error); throw error }
        }
        defer { results.cancel() }
        do {
            try await withTaskCancellationHandler {
                let _ = try await analyzer.analyzeSequence(feed.stream.stream)
                try Task.checkCancellation()
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                try await results.value
            } onCancel: { feed.stream.continuation.finish() }
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }
}

#else
enum Recognition {
    static let isSupported = false
    static func run(device: AVCaptureDevice, meter: @escaping (Double) -> Void,
                    onFlush: @escaping (@escaping () -> Void) -> Void,
                    ready: @escaping () -> Void, hear: @escaping (String, Bool) -> Void) async throws {
        throw Failure("当前构建仅支持外部语音")
    }
}
#endif
