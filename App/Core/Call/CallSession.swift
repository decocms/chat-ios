import AVFoundation
import Foundation
import WebRTC

/// One call, on Cloudflare's Realtime SFU through our Worker (Android
/// CallSession.kt, web call/session.ts): join → publish the mic → pull the
/// others' tracks, kept in step with the room's `call` event. One peer
/// connection, unified plan; every negotiation runs one at a time, because the
/// SFU takes one change per session at a time.
@MainActor
@Observable
final class CallSession {
    enum Phase: Equatable { case idle, joining, inCall, ended }

    let room: String
    let roomTitle: String
    let thread: String
    let me: String?
    private let api: ChatAPI
    /// Sends a socket command (call.mute, call.usage) on the call socket.
    var command: (String, [String: Any]) -> Void = { _, _ in }

    private(set) var phase: Phase = .idle
    private(set) var session: String?
    private(set) var muted = false
    private(set) var cameraOn = false
    private(set) var speaking: Set<String> = []
    /// Cameras on the stage, by email (yours under `me`).
    private(set) var videos: [String: RTCVideoTrack] = [:]
    var error: String?
    private(set) var joinedAt: Date?
    var names: [String: String] = [:]
    var avatars: [String: Double] = [:]

    /// Who's in the call (the room's `call` event). Pulls follow it.
    var peers: [CallPeer] = [] {
        didSet {
            guard phase == .inCall, oldValue != peers else { return }
            // My session is gone from the call: someone else's device took it, or the room dropped me.
            if let session, !peers.isEmpty, !peers.contains(where: { $0.session == session }) {
                Task { await end(error: String(localized: "A chamada caiu.")) }
                return
            }
            enqueue { await self.sync() }
        }
    }

    var foreground = true { didSet { if oldValue != foreground { enqueue { await self.sync() } } } }

    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory(encoderFactory: RTCDefaultVideoEncoderFactory(),
                                        decoderFactory: RTCDefaultVideoDecoderFactory())
    }()

    private var pc: RTCPeerConnection?
    private var mic: RTCAudioTrack?
    private var camera: RTCCameraVideoCapturer?
    private var cameraTransceiver: RTCRtpTransceiver?
    /// "session/name" → mid of what I receive; mid → whose it is.
    private var pulled: [String: String] = [:]
    private var owners: [String: (email: String, name: String)] = [:]
    private var heard: [String: Date] = [:]
    private var chain: Task<Void, Never>?
    private var loops: Task<Void, Never>?
    private var bytesBefore: Double = 0

    init(room: String, roomTitle: String, thread: String, me: String?, api: ChatAPI) {
        self.room = room
        self.roomTitle = roomTitle
        self.thread = thread
        self.me = me
        self.api = api
    }

    // MARK: Join and leave

    func join(record: Bool = true) async {
        guard phase == .idle else { return }
        phase = .joining
        guard await AVAudioApplication.requestRecordPermission() else {
            return await end(error: String(localized: "Permita o microfone em Ajustes."))
        }
        do {
            let session = try await api.callJoin(room, thread: thread, record: record)
            self.session = session
            let config = RTCConfiguration()
            config.iceServers = [RTCIceServer(urlStrings: ["stun:stun.cloudflare.com:3478"])]
            config.sdpSemantics = .unifiedPlan
            config.bundlePolicy = .maxBundle
            let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
            guard let pc = Self.factory.peerConnection(with: config, constraints: constraints, delegate: nil) else {
                throw APIError(status: 500, message: "sem conexão de mídia")
            }
            self.pc = pc
            let source = Self.factory.audioSource(with: constraints)
            let mic = Self.factory.audioTrack(with: source, trackId: "mic")
            self.mic = mic
            let sending = RTCRtpTransceiverInit()
            sending.direction = .sendOnly
            guard let transceiver = pc.addTransceiver(with: mic, init: sending) else { throw APIError(status: 500, message: "sem microfone") }
            try await publish(transceiver, name: "mic")
            phase = .inCall
            joinedAt = Date()
            command("call.mute", ["muted": false])
            startLoops()
            await sync()
        } catch {
            // C15: the action's words; the raw error ("sem conexão de mídia", the server's) goes to the log.
            await end(error: ErrorText.say(error, String(localized: "Não deu para entrar na chamada."), context: "call.join"))
        }
    }

    func leave() async {
        if let session { try? await api.callLeave(room, session: session) }
        await end(error: nil)
    }

    private func end(error: String?) async {
        loops?.cancel()
        chain?.cancel()
        if let camera { await camera.stopCapture() }
        camera = nil
        pc?.close()
        pc = nil
        videos = [:]
        speaking = []
        self.error = error
        phase = .ended
    }

    /// Samples only: a call with no media, for the UI tests.
    func setSample(peers: [CallPeer], speaking: Set<String>) {
        session = "s-me"
        phase = .inCall
        joinedAt = Date()
        self.peers = peers
        self.speaking = speaking
    }

    // MARK: Mic and camera

    func setMuted(_ value: Bool) {
        muted = value
        if let me, let index = peers.firstIndex(where: { $0.email == me }), session == "s-me" { peers[index].muted = value }
        mic?.isEnabled = !value
        command("call.mute", ["muted": value])
    }

    func toggleCamera() {
        enqueue { self.cameraOn ? await self.stopCamera() : await self.startCamera() }
    }

    private func startCamera() async {
        guard let pc, phase == .inCall, await AVCaptureDevice.requestAccess(for: .video),
              let device = RTCCameraVideoCapturer.captureDevices().first(where: { $0.position == .front })
                ?? RTCCameraVideoCapturer.captureDevices().first else { return }
        let source = Self.factory.videoSource()
        let capturer = RTCCameraVideoCapturer(delegate: source)
        // 1280×720 at most, 30 fps (Android WebRtcMedia).
        let format = RTCCameraVideoCapturer.supportedFormats(for: device)
            .filter { CMVideoFormatDescriptionGetDimensions($0.formatDescription).width <= 1280 }
            .max { CMVideoFormatDescriptionGetDimensions($0.formatDescription).width < CMVideoFormatDescriptionGetDimensions($1.formatDescription).width }
        guard let format else { return }
        do { try await capturer.startCapture(with: device, format: format, fps: 30) } catch { return }
        let track = Self.factory.videoTrack(with: source, trackId: "cam")
        let sending = RTCRtpTransceiverInit()
        sending.direction = .sendOnly
        guard let transceiver = pc.addTransceiver(with: track, init: sending) else { return }
        do {
            try await publish(transceiver, name: "cam")
            camera = capturer
            cameraTransceiver = transceiver
            if let me { videos[me] = track }
            cameraOn = true
        } catch {
            await capturer.stopCapture()
            transceiver.stopInternal()
        }
    }

    private func stopCamera() async {
        guard let session, let transceiver = cameraTransceiver else { return }
        await camera?.stopCapture()
        camera = nil
        if let mid = transceiver.mid as String? { try? await api.callClose(room, session: session, mids: [mid], names: ["cam"]) }
        transceiver.sender.track = nil
        transceiver.stopInternal()
        cameraTransceiver = nil
        if let me { videos[me] = nil }
        cameraOn = false
    }

    // MARK: Volume per person (call.per-person), yours only, kept on the device

    private var volumes: [String: Double] = [:]

    func volume(of email: String) -> Double {
        volumes[email] ?? UserDefaults.standard.object(forKey: "call.volume.\(email)") as? Double ?? 1
    }

    /// 0 = silenced for you, 1 = as is, up to 2.
    func setVolume(_ value: Double, for email: String) {
        volumes[email] = value
        if !HomeModel.usesSampleData { UserDefaults.standard.set(value, forKey: "call.volume.\(email)") }
        applyVolumes()
    }

    private func applyVolumes() {
        guard let pc else { return }
        for transceiver in pc.transceivers {
            guard let owner = owners[transceiver.mid], owner.name == "mic",
                  let track = transceiver.receiver.track as? RTCAudioTrack else { continue }
            // WebRTC's gain runs 0…10; 1 is as received.
            track.source.volume = volume(of: owner.email)
        }
    }

    // MARK: Negotiation

    /// Offer → POST tracks (push) → the SFU's answer.
    private func publish(_ transceiver: RTCRtpTransceiver, name: String) async throws {
        guard let pc, let session else { return }
        let offer = try await pc.offerAsync()
        try await pc.setLocalAsync(offer)
        let answer = try await api.callPush(room, session: session, offer: offer.sdp, push: [(transceiver.mid, name)])
        try await pc.setRemoteAsync(RTCSessionDescription(type: .answer, sdp: answer))
    }

    /// Pull what's new, drop what's gone, then map the transceivers to people.
    private func sync() async {
        guard phase == .inCall, let pc, let session else { return }
        let wanted = CallPlan.wanted(peers: peers, mySession: session, foreground: foreground)
        let (pull, close) = CallPlan.diff(wanted: wanted, pulled: pulled)
        if !close.isEmpty {
            try? await api.callClose(room, session: session, mids: close)
            pulled = pulled.filter { !close.contains($0.value) }
            for mid in close { owners[mid] = nil }
        }
        if !pull.isEmpty {
            do {
                let result = try await api.callPull(room, session: session, pull: pull)
                for (key, mid) in result.mids {
                    pulled[key] = mid
                    let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
                    if let peer = peers.first(where: { $0.session == parts.first }), parts.count == 2 {
                        owners[mid] = (peer.email, parts[1])
                    }
                }
                if result.renegotiate, let offer = result.offer {
                    try await pc.setRemoteAsync(RTCSessionDescription(type: .offer, sdp: offer))
                    let answer = try await pc.answerAsync()
                    try await pc.setLocalAsync(answer)
                    try await api.callAnswer(room, session: session, answer: answer.sdp)
                }
            } catch {
                // Try again in a moment (Android retries failed pulls after 3 s).
                Task { try? await Task.sleep(nanoseconds: 3_000_000_000); self.enqueue { await self.sync() } }
            }
        }
        applyVolumes()
        var cams: [String: RTCVideoTrack] = [:]
        if let me, let mine = videos[me] { cams[me] = mine }
        for transceiver in pc.transceivers {
            guard let owner = owners[transceiver.mid], owner.name == "cam",
                  let track = transceiver.receiver.track as? RTCVideoTrack else { continue }
            cams[owner.email] = track
        }
        videos = cams
    }

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = chain
        chain = Task { await previous?.value; await work() }
    }

    // MARK: Who speaks, and usage

    private func startLoops() {
        loops = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard let self else { return }
                await self.readLevels(reportUsage: ticks % 100 == 99)  // usage every ~30 s
                ticks += 1
            }
        }
    }

    private func readLevels(reportUsage: Bool) async {
        guard let pc else { return }
        let report = await withCheckedContinuation { (done: CheckedContinuation<RTCStatisticsReport, Never>) in
            pc.statistics { done.resume(returning: $0) }
        }
        let now = Date()
        var bytes = 0.0
        for stats in report.statistics.values {
            let kind = stats.values["kind"] as? String
            if stats.type == "inbound-rtp" {
                bytes += (stats.values["bytesReceived"] as? NSNumber)?.doubleValue ?? 0
                if kind == "audio", let mid = stats.values["mid"] as? String, let owner = owners[mid],
                   ((stats.values["audioLevel"] as? NSNumber)?.doubleValue ?? 0) > CallPlan.speakingLevel {
                    heard[owner.email] = now
                }
            } else if stats.type == "media-source", kind == "audio", !muted, let me,
                      ((stats.values["audioLevel"] as? NSNumber)?.doubleValue ?? 0) > CallPlan.speakingLevel {
                heard[me] = now
            }
        }
        let next = Set(heard.filter { now.timeIntervalSince($0.value) * 1000 < CallPlan.speakingHoldMs }.keys)
        if next != speaking { speaking = next }
        if reportUsage {
            command("call.usage", ["bytes": Int(max(0, bytes - bytesBefore))])
            bytesBefore = bytes
        }
    }
}

private extension RTCPeerConnection {
    static let noConstraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)

    func offerAsync() async throws -> RTCSessionDescription {
        try await withCheckedThrowingContinuation { done in
            offer(for: Self.noConstraints) { sdp, error in
                if let sdp { done.resume(returning: sdp) } else { done.resume(throwing: error ?? APIError(status: 500, message: "sem oferta")) }
            }
        }
    }

    func answerAsync() async throws -> RTCSessionDescription {
        try await withCheckedThrowingContinuation { done in
            answer(for: Self.noConstraints) { sdp, error in
                if let sdp { done.resume(returning: sdp) } else { done.resume(throwing: error ?? APIError(status: 500, message: "sem resposta")) }
            }
        }
    }

    func setLocalAsync(_ sdp: RTCSessionDescription) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            setLocalDescription(sdp) { error in if let error { done.resume(throwing: error) } else { done.resume() } }
        }
    }

    func setRemoteAsync(_ sdp: RTCSessionDescription) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            setRemoteDescription(sdp) { error in if let error { done.resume(throwing: error) } else { done.resume() } }
        }
    }
}
