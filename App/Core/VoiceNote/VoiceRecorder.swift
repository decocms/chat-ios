import AVFoundation
import Foundation

/// voice-note.record: records one voice note to a file, AAC 32 kbps mono (about 14 MB an hour).
///
/// No UIKit and no SwiftUI here: the Watch app can use the same type. A call, Siri or an alarm that takes the
/// microphone ends the note and keeps what was recorded (`finished` with `.interrupted`), so nothing is lost.
@MainActor
@Observable
final class VoiceRecorder {
    enum Phase: Equatable {
        case idle
        case recording(since: Date)
        /// The file is closed and complete. `reason` says why it stopped.
        case finished(URL, reason: StopReason)
        case failed(String)
    }

    enum StopReason: Equatable { case stopped, interrupted, limit }

    /// One hour: about 14 MB, far under the server's 50 MB for audio (decocms/chat shared/composition.ts
    /// MAX_AUDIO_BYTES), and 6 transcription calls of 10 minutes each (VoiceNoteSender.chunkSeconds).
    static let maxSeconds: TimeInterval = 60 * 60

    nonisolated(unsafe) static let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 16000,
        AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 32000,
        AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
    ]

    private(set) var phase: Phase = .idle
    /// Seconds recorded so far: the screen's timer.
    var elapsed: TimeInterval {
        if case let .recording(since) = phase { return Date().timeIntervalSince(since) }
        return lastDuration
    }

    private var recorder: AVAudioRecorder?
    private var lastDuration: TimeInterval = 0
    private var observers: [NSObjectProtocol] = []
    private var delegate: Delegate?
    /// The UI tests have no microphone: a silent file stands in (`DECO_FAKE_MIC`).
    private let fake: Bool

    init(fake: Bool = ProcessInfo.processInfo.environment["DECO_FAKE_MIC"] != nil) {
        self.fake = fake
    }

    /// Asks for the microphone if needed, then records into `url`. Returns false when it could not start.
    @discardableResult
    func start(into url: URL) async -> Bool {
        guard case .idle = phase else { return false }
        if fake {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            fakeURL = url
            phase = .recording(since: Date())
            return true
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            phase = .failed(String(localized: "Libere o microfone para o deco.chat em Ajustes."))
            return false
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .spokenAudio, options: [.allowBluetoothHFP])
            try session.setActive(true)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let recorder = try AVAudioRecorder(url: url, settings: Self.settings)
            let delegate = Delegate { [weak self] ok in Task { @MainActor in self?.recorderEnded(ok: ok) } }
            recorder.delegate = delegate
            guard recorder.record(forDuration: Self.maxSeconds) else {
                throw NSError(domain: "VoiceRecorder", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: String(localized: "Não deu para começar a gravar.")])
            }
            self.recorder = recorder
            self.delegate = delegate
            observe(session)
            phase = .recording(since: Date())
            return true
        } catch {
            phase = .failed(error.localizedDescription)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return false
        }
    }

    /// Ends the note. The file is complete once `phase` is `.finished`.
    func stop() { finish(.stopped) }

    /// Back to idle, for a new note. Does not delete the file: the sender owns it.
    func reset() {
        if case .recording = phase { finish(.stopped) }
        phase = .idle
        lastDuration = 0
    }

    // MARK: Private

    private var fakeURL: URL?
    private var ending: StopReason?

    private func finish(_ reason: StopReason) {
        guard case let .recording(since) = phase else { return }
        lastDuration = Date().timeIntervalSince(since)
        if fake, let url = fakeURL {
            try? Self.silentM4A(seconds: max(1, Int(lastDuration.rounded())), to: url)
            phase = .finished(url, reason: reason)
            return
        }
        guard let recorder else { return }
        ending = reason
        lastDuration = recorder.currentTime > 0 ? recorder.currentTime : lastDuration
        recorder.stop() // the delegate's audioRecorderDidFinishRecording closes the phase
    }

    private func recorderEnded(ok: Bool) {
        guard let recorder else { return }
        let url = recorder.url
        let reason = ending ?? .limit // no stop asked: record(forDuration:) reached the hour
        if ending == nil { lastDuration = Self.maxSeconds }
        self.recorder = nil
        delegate = nil
        ending = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        // An encoder error mid-note still leaves what was written before it.
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        phase = ok || size > 0 ? .finished(url, reason: reason)
            : .failed(String(localized: "A gravação falhou."))
    }

    private func observe(_ session: AVAudioSession) {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session,
                                            queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in self?.finish(.interrupted) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session,
                                            queue: .main) { [weak self] _ in
            Task { @MainActor in self?.finish(.interrupted) }
        })
    }

    private final class Delegate: NSObject, AVAudioRecorderDelegate {
        let ended: (Bool) -> Void
        init(ended: @escaping (Bool) -> Void) { self.ended = ended }
        func audioRecorderDidFinishRecording(_: AVAudioRecorder, successfully ok: Bool) { ended(ok) }
        func audioRecorderEncodeErrorDidOccur(_: AVAudioRecorder, error _: Error?) { ended(false) }
    }

    /// A short silent AAC file, for the UI tests' fake microphone.
    nonisolated static func silentM4A(seconds: Int, to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let frames = AVAudioFrameCount(16000 * seconds)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        try file.write(from: buffer)
    }
}
