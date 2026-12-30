import AVFoundation
import Speech
import SwiftUI

struct ListenError: LocalizedError { let errorDescription: String? }

/// Hears one answer. Words appear as they are said, and speech becomes text on the phone. The sound is also kept in a
/// temporary file until the words are safe, so a failed transcription can be tried again.
@MainActor @Observable
final class Listener {
    enum Phase: Equatable { case idle, preparing, listening, finishing, failed(String), denied }

    private(set) var phase = Phase.idle
    private(set) var settled = ""
    private(set) var draft = ""
    private(set) var levels = [Double](repeating: 0, count: 44)
    private(set) var began = Date.now
    private(set) var download: Progress?
    private(set) var lastHeard = Date.now

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var feed: Feed?
    @ObservationIgnored private var analyzer: SpeechAnalyzer?
    @ObservationIgnored private var results: Task<Void, Error>?
    @ObservationIgnored private var tape: URL?
    @ObservationIgnored private var interruption: NSObjectProtocol?
    @ObservationIgnored private var round = 0

    var text: String { (settled + " " + draft).split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    func start() async {
        guard phase != .preparing, phase != .listening, phase != .finishing else { return }
        discard()
        phase = .preparing
        let mine = round
        guard await AVAudioApplication.requestRecordPermission() else { phase = .denied; return }
        do {
            let transcriber = try await Self.transcriber(live: true) { [weak self] in self?.download = $0 }
            download = nil
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                throw ListenError(errorDescription: "This iPhone has no speech format to use.")
            }
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            try await analyzer.prepareToAnalyze(in: format)
            let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self, bufferingPolicy: .bufferingOldest(600))
            try await analyzer.start(inputSequence: stream)
            guard mine == round else { await analyzer.cancelAndFinishNow(); return }
            self.analyzer = analyzer
            results = Task { [weak self] in
                for try await result in transcriber.results {
                    guard let self, mine == self.round else { return }
                    let words = String(result.text.characters)
                    if result.isFinal { settled += " " + words; draft = "" } else { draft = words }
                    if words.contains(where: \.isLetter) { lastHeard = .now }
                }
            }
            try open(format: format, input: input)
            began = .now
            lastHeard = .now
            phase = .listening
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } catch {
            guard mine == round else { return }
            close()
            phase = .failed(error.localizedDescription)
        }
    }

    /// Stops listening and returns what was said. Empty means nothing was heard; nil means it failed and can be retried.
    func finish() async -> String? {
        guard phase == .listening else { return nil }
        phase = .finishing
        let mine = round
        close()
        do {
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
            try await results?.value
        } catch { settled = ""; draft = "" }
        guard mine == round else { return nil }
        let live = text
        if !live.isEmpty { return live }
        return await reread()
    }

    /// Reads the kept sound from the start.
    func reread() async -> String? {
        guard let tape else { return "" }
        phase = .finishing
        do {
            let transcriber = try await Self.transcriber(live: false) { _ in }
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            try await analyzer.start(inputAudioFile: AVAudioFile(forReading: tape), finishAfterFile: true)
            var words = ""
            for try await result in transcriber.results { words += String(result.text.characters) }
            return words.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            phase = .failed("Couldn’t turn that into text. \(error.localizedDescription)")
            return nil
        }
    }

    var canReread: Bool { tape != nil }

    /// Forgets everything, including the sound.
    func discard() {
        round += 1
        close()
        results?.cancel()
        results = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
        if let tape { try? FileManager.default.removeItem(at: tape) }
        tape = nil
        settled = ""
        draft = ""
        levels = Array(repeating: 0, count: 44)
        phase = .idle
    }

    /// Gets the speech model ahead of the first check-in.
    static func warmUp() async { _ = try? await transcriber(live: true) { _ in } }

    private static func transcriber(live: Bool, _ progress: @MainActor (Progress?) -> Void) async throws -> SpeechTranscriber {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) else {
            throw ListenError(errorDescription: "Speech to text isn’t available on this device.")
        }
        let transcriber = SpeechTranscriber(locale: locale, preset: live ? .progressiveTranscription : .transcription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            progress(request.progress)
            try await request.downloadAndInstall()
        }
        return transcriber
    }

    private func open(format: AVAudioFormat, input: AsyncStream<AnalyzerInput>.Continuation) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .default, options: [.allowBluetoothHFP])
        try session.setActive(true)
        let engine = AVAudioEngine()
        let node = engine.inputNode
        let source = node.outputFormat(forBus: 0)
        guard source.channelCount > 0, source.sampleRate > 0 else {
            throw ListenError(errorDescription: "The microphone isn’t available. A call or another app may be using it.")
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "answer-\(UUID().uuidString).caf")
        tape = url
        let feed = Feed(target: format, input: input, tape: try? AVAudioFile(forWriting: url, settings: source.settings)) { [weak self] level in
            Task { @MainActor in self?.meter(level) }
        }
        node.installTap(onBus: 0, bufferSize: 2048, format: source, block: feed.tap)
        self.feed = feed
        self.engine = engine
        engine.prepare()
        try engine.start()
        interruption = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lastHeard = .distantPast }
        }
    }

    private func close() {
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        guard engine != nil else { return }
        engine = nil
        feed?.finish()
        feed = nil
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func meter(_ level: Double) {
        guard phase == .listening else { return }
        levels.removeFirst()
        levels.append(level)
    }

    #if DEBUG
    func pretend(_ words: String) {
        phase = .listening
        settled = words
        levels = (0..<44).map { 0.35 + 0.5 * abs(sin(Double($0) * 0.7)) }
        began = .now.addingTimeInterval(-9)
        lastHeard = .distantFuture
    }
    #endif
}

/// The audio thread's side: converts each buffer for the transcriber and writes it to the tape.
private final class Feed: @unchecked Sendable {
    private let target: AVAudioFormat
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let level: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var tape: AVAudioFile?
    private var converter: AVAudioConverter?
    private var lastLevel = Date.distantPast

    init(target: AVAudioFormat, input: AsyncStream<AnalyzerInput>.Continuation, tape: AVAudioFile?, level: @escaping @Sendable (Double) -> Void) {
        self.target = target
        self.input = input
        self.tape = tape
        self.level = level
    }

    var tap: AVAudioNodeTapBlock { { [self] buffer, _ in push(buffer) } }

    func finish() {
        lock.lock(); defer { lock.unlock() }
        tape = nil
        input.finish()
    }

    private func push(_ source: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard source.frameLength > 0 else { return }
        try? tape?.write(from: source)
        if converter?.inputFormat != source.format {
            converter = AVAudioConverter(from: source.format, to: target)
            converter?.primeMethod = .none
            if source.format.channelCount == 2 { converter?.downmix = true }
            if source.format.channelCount > 2 { converter?.channelMap = [0] }
        }
        let frames = ceil(Double(source.frameLength) * target.sampleRate / source.format.sampleRate)
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: UInt32(frames) + 32) else { return }
        var consumed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, state in
            state.pointee = consumed ? .noDataNow : .haveData
            defer { consumed = true }
            return consumed ? nil : source
        }
        guard error == nil, output.frameLength > 0 else { return }
        input.yield(AnalyzerInput(buffer: output))
        guard Date.now.timeIntervalSince(lastLevel) >= 0.05 else { return }
        lastLevel = .now
        var peak = 0.0
        if let samples = output.int16ChannelData?[0] {
            for i in 0..<Int(output.frameLength) { peak = max(peak, abs(Double(samples[i])) / 32768) }
        } else if let samples = output.floatChannelData?[0] {
            for i in 0..<Int(output.frameLength) { peak = max(peak, abs(Double(samples[i]))) }
        }
        level(min(1, sqrt(peak * 2.5)))
    }
}
