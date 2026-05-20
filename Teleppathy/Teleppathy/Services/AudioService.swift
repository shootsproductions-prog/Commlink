import Foundation
import AVFoundation
import os

/// Captures microphone audio in 20 ms PCM frames and plays back inbound frames
/// through `AVAudioEngine`. Audio is sent uncompressed (16-bit mono @ 16 kHz),
/// which is reasonable for a local Wi-Fi prototype: ~32 kB/s per active talker.
final class AudioService {
    static let sampleRate: Double = 16_000
    static let frameSize: AVAudioFrameCount = 320 // 20 ms @ 16 kHz

    private let log = Logger(subsystem: "com.teleppathy.app", category: "Audio")
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let format: AVAudioFormat

    private var isCapturing = false
    private var isConfigured = false

    /// Called on a background queue with raw 16-bit little-endian mono PCM data.
    var onCapturedFrame: ((Data) -> Void)?

    init() {
        guard let fmt = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: AudioService.sampleRate,
            channels: 1,
            interleaved: true
        ) else {
            fatalError("Unable to create audio format")
        }
        self.format = fmt
    }

    func configure() throws {
        guard !isConfigured else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .voiceChat,
            options: [.allowBluetooth, .defaultToSpeaker, .duckOthers]
        )
        try session.setPreferredSampleRate(AudioService.sampleRate)
        try session.setPreferredIOBufferDuration(0.02)
        try session.setActive(true, options: [])

        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)

        let inputFormat = engine.inputNode.inputFormat(forBus: 0)
        engine.inputNode.installTap(
            onBus: 0,
            bufferSize: AudioService.frameSize,
            format: inputFormat
        ) { [weak self] buffer, _ in
            self?.handleInputBuffer(buffer, sourceFormat: inputFormat)
        }

        try engine.start()
        playerNode.play()
        isConfigured = true
    }

    func startCapture() {
        isCapturing = true
    }

    func stopCapture() {
        isCapturing = false
    }

    private func handleInputBuffer(_ buffer: AVAudioPCMBuffer, sourceFormat: AVAudioFormat) {
        guard isCapturing else { return }
        guard let converted = convert(buffer: buffer, from: sourceFormat, to: format) else { return }
        guard let int16 = converted.int16ChannelData else { return }
        let count = Int(converted.frameLength)
        let data = Data(bytes: int16[0], count: count * MemoryLayout<Int16>.size)
        onCapturedFrame?(data)
    }

    private func convert(buffer: AVAudioPCMBuffer, from source: AVAudioFormat, to target: AVAudioFormat) -> AVAudioPCMBuffer? {
        if source == target { return buffer }
        guard let converter = AVAudioConverter(from: source, to: target) else { return nil }
        let ratio = target.sampleRate / source.sampleRate
        let outCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 32)
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: outCapacity) else { return nil }
        var error: NSError?
        var consumed = false
        converter.convert(to: out, error: &error) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        if let error = error { log.error("Convert error: \(error.localizedDescription)"); return nil }
        return out
    }

    /// Schedule received PCM data to play back through the mixer.
    func play(pcm data: Data) {
        let frameCount = AVAudioFrameCount(data.count / MemoryLayout<Int16>.size)
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else { return }
        buffer.frameLength = frameCount
        data.withUnsafeBytes { raw in
            guard let src = raw.baseAddress?.assumingMemoryBound(to: Int16.self) else { return }
            guard let dst = buffer.int16ChannelData?[0] else { return }
            dst.update(from: src, count: Int(frameCount))
        }
        playerNode.scheduleBuffer(buffer, completionHandler: nil)
    }
}
