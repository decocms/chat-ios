import AVFoundation
import QuickLook
import Speech
import SwiftUI

/// composer.emoji: a grid with "Buscar emoji…", by the emoji's Unicode name.
struct EmojiPicker: View {
    let pick: (String) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    static let all: [String] = {
        let ranges: [ClosedRange<UInt32>] = [0x1F600 ... 0x1F64F, 0x1F44B ... 0x1F64F, 0x1F680 ... 0x1F6C5, 0x1F300 ... 0x1F5FF,
                                             0x1F900 ... 0x1F9FF, 0x2600 ... 0x26FF, 0x2700 ... 0x27BF]
        var seen = Set<String>()
        return ranges.flatMap { $0 }.compactMap(Unicode.Scalar.init).filter(\.properties.isEmojiPresentation)
            .map(String.init).filter { seen.insert($0).inserted }
    }()

    private var shown: [String] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Self.all }
        return Self.all.filter { ($0.unicodeScalars.first?.properties.name ?? "").lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            TextField("Buscar emoji…", text: $query)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .decoInput()
                .padding(.horizontal, 12)
                .accessibilityIdentifier("emoji.search")
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                    ForEach(shown, id: \.self) { emoji in
                        Button(emoji) { pick(emoji); dismiss() }.font(.inter(size: 30))
                            .accessibilityIdentifier("emoji.\(emoji)")
                    }
                }
                .padding(12)
            }
            .navigationTitle("Emoji").navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

/// composer.dictation: the microphone writes into the draft, on the device.
@MainActor
@Observable
final class Dictation {
    private(set) var listening = false
    /// Why dictation did not start, for the room's snackbar (RoomView hands it over and clears it): never red under
    /// the composer, never the system's own text.
    private(set) var error: String?

    func clearError() { error = nil }
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func toggle(into draft: Binding<String>) async {
        if listening { stop(); return }
        guard await Self.authorized() else {
            error = String(localized: "Permita o microfone em Ajustes.")
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale.current), recognizer.isAvailable else {
            error = String(localized: "Ditado indisponível agora.")
            return
        }
        let base = draft.wrappedValue
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.request = request
        do {
            try AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: .duckOthers)
            try AVAudioSession.sharedInstance().setActive(true, options: .notifyOthersOnDeactivation)
            let input = engine.inputNode
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try engine.start()
        } catch {
            Snack.log.error("dictation failed: \(String(describing: error), privacy: .public)")
            self.error = String(localized: "Ditado indisponível agora.")
            return
        }
        listening = true
        error = nil
        task = recognizer.recognitionTask(with: request) { result, failure in
            Task { @MainActor in
                if let text = result?.bestTranscription.formattedString {
                    draft.wrappedValue = base.isEmpty ? text : base + " " + text
                }
                if failure != nil || result?.isFinal == true { self.stop() }
            }
        }
    }

    func stop() {
        guard listening else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        listening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func authorized() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        let mic = await AVAudioApplication.requestRecordPermission()
        return speech && mic
    }
}

/// The file viewer (chat.attachments, files.viewer): downloads with the
/// person's token, then QuickLook shows it (images, PDF, audio, video, text).
/// files.viewer + files.zoom: full screen, share (Baixar) and Fechar; pinch to
/// zoom; swipe between the thread's images when several are given.
struct FileViewer: UIViewControllerRepresentable {
    var urls: [URL]
    var index = 0

    init(url: URL) { urls = [url] }
    init(urls: [URL], index: Int) { self.urls = urls; self.index = index }

    func makeUIViewController(context: Context) -> UINavigationController {
        let preview = QLPreviewController()
        preview.dataSource = context.coordinator
        preview.currentPreviewItemIndex = index
        return UINavigationController(rootViewController: preview)
    }

    func updateUIViewController(_: UINavigationController, context _: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(urls: urls) }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let urls: [URL]
        init(urls: [URL]) { self.urls = urls }
        func numberOfPreviewItems(in _: QLPreviewController) -> Int { urls.count }
        func previewController(_: QLPreviewController, previewItemAt i: Int) -> QLPreviewItem { urls[i] as NSURL }
    }
}

/// Downloads a room file to a temporary file named after it, for the viewer.
enum FileDownload {
    /// A playable sample for the UI tests: mono 8 kHz 8-bit silence.
    static func silentWAV(seconds: Int) -> Data {
        let rate = 8000, count = rate * seconds
        func le32(_ v: Int) -> [UInt8] { (0 ..< 4).map { UInt8((v >> ($0 * 8)) & 0xFF) } }
        func le16(_ v: Int) -> [UInt8] { (0 ..< 2).map { UInt8((v >> ($0 * 8)) & 0xFF) } }
        var bytes = Array("RIFF".utf8) + le32(36 + count) + Array("WAVEfmt ".utf8)
        bytes += le32(16) + le16(1) + le16(1) + le32(rate) + le32(rate) + le16(1) + le16(8)
        bytes += Array("data".utf8) + le32(count) + [UInt8](repeating: 128, count: count)
        return Data(bytes)
    }

    static func local(_ file: Message.File, room: String, api: ChatAPI) async throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "files/\(file.id)", directoryHint: .isDirectory)
        let url = dir.appending(path: file.name.isEmpty ? file.id : file.name)
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let data = HomeModel.usesSampleData
            ? (file.type.hasPrefix("audio/") ? silentWAV(seconds: 2) : Data("arquivo de exemplo".utf8))
            : try await api.file(room, file.id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }
}
