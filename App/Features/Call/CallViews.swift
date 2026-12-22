import AVKit
import SwiftUI
import WebRTC

/// call.stage: everyone in the call as tiles — their camera, else their face —
/// with who's speaking ringed, mic state, and the controls (mic, camera,
/// minimize, hang up). Android CallStage, web call/Stage.svelte.
struct CallStage: View {
    let call: CallSession
    let hub: CallHub

    var body: some View {
        let people = CallPlan.people(peers: call.peers, me: call.me)
        VStack(spacing: 0) {
            HStack {
                Button { hub.showStage = false } label: { Image(systemName: "chevron.down").font(.inter(.title3).weight(.semibold)) }
                    .accessibilityLabel("Minimizar").accessibilityIdentifier(A11y.Call.minimize)
                Spacer()
                VStack(spacing: 2) {
                    Text(call.roomTitle).font(.inter(.headline)).lineLimit(1)
                    if let joined = call.joinedAt {
                        Text(timerInterval: joined ... Date.distantFuture, countsDown: false).font(.inter(.caption)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.7))
                    } else {
                        Text("Entrando…").font(.inter(.caption)).foregroundStyle(.white.opacity(0.7))
                    }
                }
                Spacer()
                if CallPlan.recording(call.peers) {
                    Label("Gravando", systemImage: "record.circle").font(.inter(.caption).weight(.semibold)).foregroundStyle(.red)
                        .accessibilityIdentifier(A11y.Call.recording)
                } else {
                    Color.clear.frame(width: 24, height: 24)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            if let error = call.error {
                Text(verbatim: error).font(.inter(.footnote)).foregroundStyle(.white).padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(.red.opacity(0.8)))
            }
            Spacer(minLength: 0)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: people.count <= 1 ? 1 : 2), spacing: 10) {
                ForEach(people, id: \.session) { peer in
                    tile(peer, tall: people.count <= 2)
                }
            }
            .padding(12)
            Spacer(minLength: 0)
            controls
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .background(Color(hex: 0x111111).ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Call.stage)
    }

    private func tile(_ peer: CallPeer, tall: Bool) -> some View {
        let name = peer.email == call.me ? String(localized: "Você") : (call.names[peer.email] ?? peer.email.split(separator: "@").first.map(String.init) ?? peer.email)
        let speaking = call.speaking.contains(peer.email)
        return ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x1E1E1E))
            if let track = call.videos[peer.email] {
                VideoView(track: track, mirror: peer.email == call.me).clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                Avatar(email: peer.email, name: call.names[peer.email] ?? peer.email, photoVersion: call.avatars[peer.email], size: 72)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(spacing: 4) {
                if peer.muted == true { Image(systemName: "mic.slash.fill").font(.inter(.caption2)) }
                if peer.tracks.contains("screen") { Image(systemName: "rectangle.on.rectangle").font(.inter(.caption2)) }
                Text(name).font(.inter(.caption).weight(.semibold)).lineLimit(1)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(.black.opacity(0.5)))
            .padding(8)
        }
        .frame(height: tall ? 260 : 180)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(speaking ? Color(hex: 0x009A41) : .clear, lineWidth: 3))
        .overlay(alignment: .topTrailing) {
            if peer.email != call.me, call.volume(of: peer.email) == 0 {
                Image(systemName: "speaker.slash.fill").font(.inter(.caption)).padding(8)
                    .accessibilityLabel("Silenciado pra você").accessibilityIdentifier(A11y.Call.silenced(peer.email))
            }
        }
        // call.per-person: how loud this person is, for you only.
        .contextMenu {
            if peer.email != call.me {
                Button { call.setVolume(call.volume(of: peer.email) == 0 ? 1 : 0, for: peer.email) } label: {
                    Label(call.volume(of: peer.email) == 0 ? "Ouvir de novo" : "Silenciar pra mim",
                          systemImage: call.volume(of: peer.email) == 0 ? "speaker.wave.2" : "speaker.slash")
                }
                .accessibilityIdentifier(A11y.Call.silence(peer.email))
                Picker("Volume", selection: Binding(get: { call.volume(of: peer.email) }, set: { call.setVolume($0, for: peer.email) })) {
                    Text("50%").tag(0.5)
                    Text("100%").tag(1.0)
                    Text("150%").tag(1.5)
                    Text("200%").tag(2.0)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(speaking ? "falando" : "")
        .accessibilityIdentifier(A11y.Call.tile(peer.email))
    }

    private var controls: some View {
        HStack(spacing: 14) {
            round(call.muted ? "mic.slash.fill" : "mic.fill", on: !call.muted, label: call.muted ? "Ligar microfone" : "Silenciar",
                  id: A11y.Call.mic) { call.setMuted(!call.muted) }
            round(call.cameraOn ? "video.fill" : "video.slash.fill", on: call.cameraOn,
                  label: call.cameraOn ? "Desligar câmera" : "Ligar câmera", id: A11y.Call.camera) { call.toggleCamera() }
            // call.devices: where the sound goes (the system's picker) and which mic.
            Menu {
                Section("Microfone") {
                    ForEach(AVAudioSession.sharedInstance().availableInputs ?? [], id: \.uid) { input in
                        Button {
                            try? AVAudioSession.sharedInstance().setPreferredInput(input)
                        } label: {
                            if AVAudioSession.sharedInstance().currentRoute.inputs.contains(where: { $0.uid == input.uid }) {
                                Label(input.portName, systemImage: "checkmark")
                            } else {
                                Text(input.portName)
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis").font(.inter(.title3))
                    .frame(width: 60, height: 60).background(Circle().fill(.white.opacity(0.15)))
            }
            .accessibilityLabel("Mais opções").accessibilityIdentifier(A11y.Call.more)
            RoutePicker()
                .frame(width: 60, height: 60).background(Circle().fill(.white.opacity(0.15)))
                .accessibilityLabel("Saída de áudio").accessibilityIdentifier(A11y.Call.output)
            Button { Task { await hub.leave() } } label: {
                Image(systemName: "phone.down.fill").font(.inter(.title3))
                    .frame(width: 60, height: 60).background(Circle().fill(Color(hex: 0xDF2225)))
            }
            .accessibilityLabel("Desligar").accessibilityIdentifier(A11y.Call.hangUp)
        }
        .padding(.vertical, 18)
    }

    private func round(_ icon: String, on: Bool, label: LocalizedStringKey, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.inter(.title3))
                .frame(width: 60, height: 60)
                .background(Circle().fill(on ? .white.opacity(0.15) : .white))
                .foregroundStyle(on ? .white : .black)
        }
        .accessibilityLabel(label).accessibilityIdentifier(id)
    }
}

/// The system's audio output picker (speaker, AirPods, car…).
private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context _: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .white
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_: AVRoutePickerView, context _: Context) {}
}

/// A camera track on screen.
struct VideoView: UIViewRepresentable {
    let track: RTCVideoTrack
    var mirror = false

    func makeUIView(context _: Context) -> RTCMTLVideoView {
        let view = RTCMTLVideoView()
        view.videoContentMode = .scaleAspectFill
        track.add(view)
        if mirror { view.transform = CGAffineTransform(scaleX: -1, y: 1) }
        return view
    }

    func updateUIView(_: RTCMTLVideoView, context _: Context) {}

    static func dismantleUIView(_ view: RTCMTLVideoView, coordinator _: ()) {}
}

/// call.persist: while you're in a call and not looking at it, a green pill
/// floating over the bottom of the app brings it back (a mini player).
struct CallStrip: View {
    let call: CallSession
    let hub: CallHub

    var body: some View {
        Button { hub.showStage = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "phone.fill").font(.inter(.caption))
                Text("Na call · \(call.roomTitle)").font(.inter(.footnote).weight(.semibold)).lineLimit(1)
                if let joined = call.joinedAt {
                    Text(timerInterval: joined ... Date.distantFuture, countsDown: false).font(.inter(.footnote)).monospacedDigit()
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16).frame(height: 40)
            .background(Capsule().fill(Color(hex: 0x009A41)).shadow(color: .black.opacity(0.2), radius: 8, y: 3))
        }
        .accessibilityIdentifier(A11y.Call.strip)
    }
}

/// call.ring: someone calls you in a DM — Recusar / Atender, until the ring ends.
struct RingCard: View {
    let ring: CallHub.Ring
    let decline: () -> Void
    let answer: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text(ring.name).font(.inter(.title3).weight(.semibold))
            Text("está ligando…").font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
            HStack(spacing: 40) {
                Button(action: decline) {
                    Image(systemName: "phone.down.fill").font(.inter(.title3)).foregroundStyle(.white)
                        .frame(width: 60, height: 60).background(Circle().fill(Color(hex: 0xDF2225)))
                }
                .accessibilityLabel("Recusar").accessibilityIdentifier(A11y.Call.decline)
                Button(action: answer) {
                    Image(systemName: "phone.fill").font(.inter(.title3)).foregroundStyle(.white)
                        .frame(width: 60, height: 60).background(Circle().fill(Color(hex: 0x009A41)))
                }
                .accessibilityLabel("Atender").accessibilityIdentifier(A11y.Call.answer)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 24).fill(Theme.card).shadow(radius: 20))
        .padding(16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Call.ring)
    }
}
