import SwiftUI

/// voice-note.recorder: the state of one note on screen, from the microphone to your Inbox.
@MainActor
@Observable
final class RecorderModel {
    enum State: Equatable {
        case starting
        case recording
        case sending
        case sent
        /// The note is kept on the device; "Tentar de novo" sends it again, and the next open of the app does too.
        case failed(String)
        /// No microphone (permission off) or it would not start.
        case unavailable(String)
    }

    let recorder: VoiceRecorder
    let sender: VoiceNoteSender
    private(set) var state: State = .starting
    /// A call or Siri took the microphone: what was recorded goes, and the screen says so.
    private(set) var interrupted = false
    private var noteID: String?

    init(sender: VoiceNoteSender, recorder: VoiceRecorder? = nil) {
        self.sender = sender
        self.recorder = recorder ?? VoiceRecorder()
    }

    func start() async {
        guard state == .starting, noteID == nil else { return }
        let note = VoiceNoteSender.newNote(in: sender.directory)
        noteID = note.id
        if await recorder.start(into: note.url) {
            state = .recording
        } else if case let .failed(message) = recorder.phase {
            state = .unavailable(message)
        }
    }

    func stop() { recorder.stop() }

    /// The recorder's file is closed (stop, a call, the hour's limit): keep it, then send it.
    func recorderChanged() async {
        guard case let .finished(_, reason) = recorder.phase, state == .recording, let noteID else {
            if case let .failed(message) = recorder.phase, state == .recording { state = .failed(message) }
            return
        }
        interrupted = reason == .interrupted
        do {
            try await sender.keep(id: noteID, duration: recorder.elapsed)
        } catch {
            state = .failed(error.localizedDescription)
            return
        }
        await send()
    }

    func send() async {
        guard let noteID else { return }
        state = .sending
        do {
            try await sender.send(noteID)
            state = .sent
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// "Descartar": the note is deleted and nothing is sent.
    func discard() async {
        recorder.reset()
        if let noteID { await sender.discard(noteID) }
    }
}

/// voice-note.recorder: full screen, the time running and one big stop button. Opened by the Action Button
/// (RecordToInboxIntent) or `cx.deco.ios://record`. It shows nothing of your rooms, so it opens over the app lock.
struct RecorderView: View {
    @State private var model: RecorderModel
    @State private var confirmDiscard = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init(sender: VoiceNoteSender) {
        _model = State(initialValue: RecorderModel(sender: sender))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if model.state == .recording {
                    Button { confirmDiscard = true } label: {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44)
                            .foregroundStyle(Theme.foreground)
                    }
                    .accessibilityLabel(Text("Descartar"))
                    .accessibilityIdentifier(A11y.Recorder.discard)
                }
                Spacer()
            }
            .frame(height: 44)
            .padding(.horizontal, 8)

            Spacer()
            Text("Inbox")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.mutedForeground)
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                Text(VoiceNoteSender.clock(model.recorder.elapsed))
                    .font(.system(size: 64, weight: .light).monospacedDigit())
                    .foregroundStyle(Theme.foreground)
                    .accessibilityIdentifier(A11y.Recorder.timer)
            }
            .padding(.top, 8)
            status
                .frame(minHeight: 44)
                .padding(.horizontal, 32)
                .padding(.top, 12)
            Spacer()
            actions
                .padding(.bottom, 48)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        // A container: its id must not replace the ids of the buttons inside.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Recorder.screen)
        .task { await model.start() }
        .onChange(of: model.recorder.phase) { _, _ in Task { await model.recorderChanged() } }
        .onChange(of: model.state) { _, now in
            guard now == .sent else { return }
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                dismiss()
            }
        }
        .confirmationDialog("Descartar a gravação?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Descartar", role: .destructive) {
                Task {
                    await model.discard()
                    dismiss()
                }
            }
        } message: {
            Text("Nada vai para o seu Inbox.")
        }
        .interactiveDismissDisabled(model.state == .recording || model.state == .sending)
    }

    @ViewBuilder private var status: some View {
        Group {
            switch model.state {
            case .starting:
                Text("Preparando o microfone…")
            case .recording:
                HStack(spacing: 8) {
                    Circle().fill(Theme.destructive).frame(width: 10, height: 10)
                    Text("Gravando. Ao parar, vai para o seu Inbox.")
                }
            case .sending:
                HStack(spacing: 8) {
                    ProgressView()
                    if model.interrupted { Text("Gravação interrompida. Enviando o que foi gravado…") }
                    else { Text("Transcrevendo e enviando…") }
                }
            case .sent:
                Label("No seu Inbox", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.success)
            case let .failed(message):
                Text("Não deu para enviar: \(message). A gravação está salva no aparelho.")
            case let .unavailable(message):
                Text(message)
            }
        }
        .font(.system(size: 15))
        .foregroundStyle(Theme.mutedForeground)
        .multilineTextAlignment(.center)
        .accessibilityIdentifier(A11y.Recorder.status)
    }

    @ViewBuilder private var actions: some View {
        switch model.state {
        case .starting, .recording:
            Button { model.stop() } label: {
                ZStack {
                    Circle().fill(Theme.destructive).frame(width: 96, height: 96)
                    RoundedRectangle(cornerRadius: 8).fill(Color.white).frame(width: 32, height: 32)
                }
                .frame(width: 120, height: 120)
                .contentShape(Circle())
            }
            .disabled(model.state != .recording)
            .accessibilityLabel(Text("Parar e enviar"))
            .accessibilityIdentifier(A11y.Recorder.stop)
        case .sending, .sent:
            Color.clear.frame(width: 120, height: 120)
        case .failed:
            VStack(spacing: 12) {
                Button { Task { await model.send() } } label: {
                    Text("Tentar de novo").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.primary)
                .accessibilityIdentifier(A11y.Recorder.retry)
                Button("Fechar") { dismiss() }.tint(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Recorder.close)
            }
            .padding(.horizontal, 32)
        case .unavailable:
            VStack(spacing: 12) {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text("Abrir Ajustes").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.primary)
                .accessibilityIdentifier(A11y.Recorder.settings)
                Button("Fechar") { dismiss() }.tint(Theme.mutedForeground)
                    .accessibilityIdentifier(A11y.Recorder.close)
            }
            .padding(.horizontal, 32)
        }
    }
}

/// The sample data's server (`DECO_SAMPLE_DATA`): nothing leaves the device. `DECO_VOICE_FAIL=<n>` fails the first
/// n uploads, for the retry's screens and tests.
final class SampleVoiceNoteServer: VoiceNoteServer {
    static let shared = SampleVoiceNoteServer()
    private var failures = Int(ProcessInfo.processInfo.environment["DECO_VOICE_FAIL"] ?? "") ?? 0
    private(set) var posts: [String] = []

    func inboxRoom() async throws -> String { SmartInbox.sampleID }

    func transcribe(room _: String, audio _: Data, type _: String, lang _: String) async throws -> String {
        try await Task.sleep(for: .milliseconds(400))
        return "Lembrar de mandar a proposta pra Ana até sexta."
    }

    func upload(room _: String, data _: Data, name: String, type _: String) async throws -> String {
        try await Task.sleep(for: .milliseconds(300))
        if failures > 0 {
            failures -= 1
            throw APIError(status: 503, message: "servidor indisponível")
        }
        return "f-\(name)"
    }

    func post(room _: String, text: String, files _: [String], clientID _: String) async throws { posts.append(text) }
}
