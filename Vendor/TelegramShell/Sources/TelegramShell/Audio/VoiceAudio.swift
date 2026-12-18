import AVFoundation

/// What Telegram knows about a voice message before playing it: its length and its 100-sample waveform. Telegram gets
/// both with the message; the shell reads them off the demo file once.
public enum VoiceAudio {
    public struct Info: Sendable {
        public var duration: TimeInterval
        /// 100 samples, 0...31 (5 bits each, as Telegram packs them: AudioWaveform.swift, `peak: 31`).
        public var waveform: [UInt8]
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: Info] = [:]

    public static func url(for file: String) -> URL? {
        Bundle.main.url(forResource: file, withExtension: nil) ?? Bundle.module.url(forResource: file, withExtension: nil)
    }

    public static func info(for file: String) -> Info {
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[file] { return cached }
        let info = read(file)
        cache[file] = info
        return info
    }

    private static func read(_ file: String) -> Info {
        guard let url = url(for: file), let audio = samples(of: url), !audio.samples.isEmpty else {
            return Info(duration: 0, waveform: Array(repeating: 0, count: 100))
        }
        // The loudest sample of each hundredth of the recording, against a ceiling of 1.8 times their mean (at least
        // 2500 of 32767): louder ones are cut to it, and the ceiling is 31 (ManagedAudioRecorder.swift:644-680, :723-760).
        let count = 100
        var peaks = [Float](repeating: 0, count: count)
        for (i, sample) in audio.samples.enumerated() {
            let bucket = min(count - 1, i * count / audio.samples.count)
            peaks[bucket] = max(peaks[bucket], abs(sample))
        }
        let ceiling = max(peaks.reduce(0, +) / Float(count) * 1.8, 2500.0 / 32767.0)
        let waveform = peaks.map { UInt8(min($0, ceiling) * 31 / ceiling) }
        return Info(duration: Double(audio.samples.count) / audio.sampleRate, waveform: waveform)
    }

    /// The whole file as mono samples in -1...1.
    public static func samples(of url: URL) -> (samples: [Float], sampleRate: Double)? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let format = file.processingFormat
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              (try? file.read(into: buffer)) != nil, let channels = buffer.floatChannelData else { return nil }
        let length = Int(buffer.frameLength)
        let channelCount = Int(format.channelCount)
        var mono = [Float](repeating: 0, count: length)
        for channel in 0 ..< channelCount {
            let data = channels[channel]
            for i in 0 ..< length { mono[i] += data[i] / Float(channelCount) }
        }
        return (mono, format.sampleRate)
    }
}
