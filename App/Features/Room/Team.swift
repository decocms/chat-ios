import SwiftUI

/// A person's agents in Pessoas (Pamela's design "B", decocms/chat#1374): one chip per person with the lead agent's mark
/// and "+N", and the sheet "Agents de <Nome> · N" a tap opens. The rules are pure, so they are unit-tested. The web's
/// web/features/room-sidebar/teamMarks.ts (marks, byActivity), profile/agentLive.ts (working, usage, account) and
/// agents/model.ts + planPace.ts (usageMeters, planPace). Android: `features/room/Team.kt`.
enum Team {
    /// A "doing" ack older than this is not current work (the web's DOING_MS).
    static let doingMs: Double = 20 * 60_000
    static let hourMs: Double = 3_600_000

    /// Green listening, amber working, gray off or offline.
    enum State: Int { case working = 0, listening, off }

    /// One agent beside a person, and what its card says.
    struct Mark: Equatable, Identifiable {
        let key: String
        /// Its @name here; nil when its process did not say one.
        let name: String?
        /// What picks its tile: its kind, or the model it reported.
        let via: String
        let state: State
        /// Its switch here (only your own can be off).
        let on: Bool
        /// The model its process reports, readable ("Claude Opus 5.5"); nil = no process here.
        let model: String?
        /// Its machine's name: only your own agents say it.
        let machine: String?
        /// How full its context is, 0 to 100; nil = not reported.
        let context: Int?
        /// When its process was last seen (epoch ms).
        let seenAt: Double?
        /// Its plan usage: only your own agents report it.
        let usage: InboxAgents.Usage?
        var id: String { key }
        var provider: String { Team.providerName(via) }
        var title: String { name.map { "@\($0)" } ?? provider }
    }

    /// `email`'s agents here, the most active first: yours are the room's list of your agents (callable, else `mine`),
    /// another person's are the processes the room sees. Working = your agent's own session at work, or a fresh "doing" ack.
    static func marks(_ room: AgentsRoom, acks: [Ack], email: String, me: String?, now: Double = Date().timeIntervalSince1970 * 1000) -> [Mark] {
        func working(_ name: String?) -> Bool {
            guard let name, let ack = acks.filter({ $0.email == email && $0.name == name }).max(by: { $0.ts < $1.ts }) else { return false }
            return ack.status == "doing" && now - ack.ts < doingMs
        }
        func state(on: Bool, working: Bool, listening: Bool) -> State {
            on && working ? .working : listening ? .listening : .off
        }
        let callable = (room.callable ?? []).filter { $0.email == me }
        var marks: [Mark]
        if let me, email == me, !callable.isEmpty || room.mine != nil {
            if !callable.isEmpty {
                marks = callable.map { row in
                    let process = room.agents.first { row.process != nil && $0.id == row.process }
                        ?? room.agents.first { $0.email == me && $0.name == row.name }
                    let mine = room.mine?.first { $0.id == row.id || $0.name == row.name }
                    let machineID = row.machine ?? mine?.machine ?? process?.machine
                    return Mark(key: "\(row.source):\(row.id)", name: row.name, via: row.kind ?? mine?.kind ?? process?.who ?? "claude",
                                state: state(on: row.on, working: mine?.working == true || working(row.name), listening: row.listening),
                                on: row.on, model: process.map { prettyModel($0.who) },
                                machine: mine?.machine_name ?? room.machines?.first { $0.id == machineID }?.name,
                                context: (row.context ?? process?.context)?.percent, seenAt: process?.seen_at, usage: mine?.usage)
                }
            } else {
                marks = (room.mine ?? []).map { row in
                    let process = room.agents.first { row.process != nil && $0.id == row.process }
                    return Mark(key: "agent:\(row.id)", name: row.name, via: row.kind ?? process?.who ?? "claude",
                                state: state(on: row.on == true, working: row.working == true || working(row.name), listening: row.listening == true),
                                on: row.on == true, model: process.map { prettyModel($0.who) },
                                machine: row.machine_name ?? room.machines?.first { $0.id == row.machine }?.name,
                                context: process?.context?.percent, seenAt: process?.seen_at, usage: row.usage)
                }
            }
        } else {
            marks = processes(room.agents, email: email).enumerated().map { i, agent in
                Mark(key: "\(i):\(agent.id ?? agent.who)", name: agent.name, via: agent.who,
                     state: state(on: true, working: working(agent.name), listening: agent.listening), on: true,
                     model: agent.who.isEmpty ? nil : prettyModel(agent.who), machine: nil,
                     context: agent.context?.percent, seenAt: agent.seen_at, usage: nil)
            }
        }
        return byActivity(marks)
    }

    /// A person's processes as the web's agentRows: the listening first, one per model and folder, at least 3.
    private static func processes(_ agents: [FullAgent], email: String) -> [FullAgent] {
        var seen = Set<String>()
        let theirs = agents.filter { $0.email == email }
        let sorted = theirs.filter(\.listening) + theirs.filter { !$0.listening }
        let rows = sorted.filter { agent in
            let id = prettyModel(agent.who) + (agent.repo ?? "")
            return seen.insert(id).inserted || agent.listening
        }
        return Array(rows.prefix(max(3, rows.filter(\.listening).count)))
    }

    /// The most active first (working, then listening, then off), else in the room's order. The first is the lead.
    static func byActivity(_ marks: [Mark]) -> [Mark] {
        marks.enumerated().sorted { ($0.element.state.rawValue, $0.offset) < ($1.element.state.rawValue, $1.offset) }.map(\.element)
    }

    /// "claude-opus-5-5" → "Claude Opus 5.5" (the web's prettyModel); anything else as it is.
    static func prettyModel(_ value: String) -> String {
        guard let m = value.wholeMatch(of: /(?i)claude-(opus|sonnet|haiku|fable)-(\d+)-(\d+)(?:-\d{8})?/) else { return value }
        return "Claude \(m.1.prefix(1).uppercased())\(m.1.dropFirst().lowercased()) \(m.2).\(m.3)"
    }

    /// The client's name in the card ("Claude Code · testmac").
    static func providerName(_ via: String) -> String {
        if via.lowercased().contains("opencode") { return "OpenCode" }
        switch Theme.AgentKind(via) {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .gemini: return "Gemini"
        case .cursor: return "Cursor"
        case .copilot: return "Copilot"
        case .opencode: return "OpenCode"
        }
    }

    // MARK: Plan usage (your own agents only)

    /// The account line under the lead's name: email · plan · model (without "Claude ").
    static func planLine(_ mark: Mark) -> String {
        let account = mark.usage?.account.flatMap { $0.email.isEmpty ? nil : $0 }
        let plan = (account?.plan ?? (account != nil ? mark.usage?.plan : nil)).flatMap { $0.isEmpty ? nil : $0.prefix(1).uppercased() + $0.dropFirst() }
        let model = mark.model?.replacing(/^(?i)Claude\s+/, with: "")
        return [account?.email, plan, model].compactMap { $0 }.joined(separator: " · ")
    }

    enum Window: String {
        case fiveHour, week
        var length: Double { self == .fiveHour ? 5 * Team.hourMs : 7 * 24 * Team.hourMs }
        var first: Double { self == .fiveHour ? Team.hourMs : 24 * Team.hourMs }
        var step: Double { self == .fiveHour ? Team.hourMs / 6 : Team.hourMs }
    }

    /// `pace` = % of the window passed when read; `end` = % used at the reset at this pace.
    enum Pace: Equatable {
        /// About `left` % over at the reset.
        case left(pace: Double, left: Int)
        case on(pace: Double)
        /// Out of plan at about `outMs` (epoch ms).
        case out(pace: Double, outMs: Double)
        var pace: Double {
            switch self {
            case .left(let p, _), .on(let p), .out(let p, _): p
            }
        }
    }

    /// One bar: `pct` used, `resetsMs` when it resets (nil = unknown), its pace tick and projection.
    struct Meter: Equatable {
        let window: Window
        let pct: Int
        let resetsMs: Double?
        let pace: Pace?
    }

    /// The meters of a usage; `stale` = older than an hour (dimmed, no projection).
    struct Meters: Equatable {
        let meters: [Meter]
        let stale: Bool
    }

    /// 5h and Semana, each only when known and not reset yet; nil when none is left.
    static func meters(_ usage: InboxAgents.Usage?, now: Double = Date().timeIntervalSince1970 * 1000) -> Meters? {
        guard let usage else { return nil }
        let at = usage.at ?? 0
        // A session that stands still sends its last percents again with a new `at`: no projection from such a reading.
        let old = [usage.five_hour, usage.seven_day].contains { w in w.map { $0.resets_at > 0 && $0.resets_at * 1000 <= at } ?? false }
        let meters: [Meter] = [(Window.fiveHour, usage.five_hour), (.week, usage.seven_day)].compactMap { window, w in
            guard let w, !(w.resets_at > 0 && w.resets_at * 1000 < now) else { return nil }
            let pct = min(100, max(0, w.pct))
            return Meter(window: window, pct: Int(pct.rounded()), resetsMs: w.resets_at > 0 ? w.resets_at * 1000 : nil,
                         pace: old ? nil : pace(window, pct: pct, resetsAt: w.resets_at, at: at, now: now))
        }
        if meters.isEmpty { return nil }
        return Meters(meters: meters, stale: max(0, now - at) > hourMs)
    }

    /// The pace and projection of one window read at `at` (epoch ms), as the web's planPace. Nil: the window just
    /// started, the reading is old, the reset is unknown or passed, or the plan is used up.
    static func pace(_ window: Window, pct: Double, resetsAt: Double, at: Double, now: Double) -> Pace? {
        let reset = resetsAt * 1000
        let passed = at - (reset - window.length)
        if resetsAt <= 0 || reset <= now || passed < window.first || passed >= window.length { return nil }
        if abs(now - at) > hourMs || pct >= 100 { return nil }
        let pace = passed / window.length * 100
        let end = pct / pace * 100
        // Five points of margin: more than the rounded percent can move `end`.
        if end > 105 {
            let out = reset - window.length + passed * 100 / pct
            if out <= now { return nil }
            let near = (out / window.step).rounded() * window.step
            return .out(pace: pace, outMs: near > now ? near : near + window.step)
        }
        if end >= 95 { return .on(pace: pace) }
        // Before half of the window, half a point of usage moves this by more than 1: steps of 5.
        let by: Double = pace < 50 ? 5 : 1
        return .left(pace: pace, left: Int(((100 - end) / by).rounded() * by))
    }

    private static func pt(_ locale: Locale) -> Bool { locale.language.languageCode?.identifier == "pt" }

    /// When a window resets: "17:45" for 5h, "ter 03:45" for the week.
    static func resets(_ meter: Meter, zone: TimeZone = .current, locale: Locale = .current) -> String? {
        guard let ms = meter.resetsMs else { return nil }
        let date = Date(timeIntervalSince1970: ms / 1000)
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = zone
        let time = date.formatted(style)
        if meter.window == .fiveHour { return time }
        var day = Date.FormatStyle(locale: locale).weekday(.abbreviated)
        day.timeZone = zone
        return "\(date.formatted(day).replacingOccurrences(of: ".", with: "")) \(time)"
    }

    /// When the plan runs out, as the sentence says it: "quinta às 15h", "Thursday at 3 PM"; in the 5 hours, only the time.
    static func outWhen(_ window: Window, outMs: Double, zone: TimeZone = .current, locale: Locale = .current) -> String {
        let date = Date(timeIntervalSince1970: outMs / 1000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let h = calendar.component(.hour, from: date), m = calendar.component(.minute, from: date)
        let time: String
        if pt(locale) {
            time = "\(h < 2 ? "à" : "às") \(h)h\(m != 0 ? String(format: "%02d", m) : "")"
        } else {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US")
            f.timeZone = zone
            f.dateFormat = m != 0 ? "h:mm a" : "h a"
            time = "at \(f.string(from: date))"
        }
        if window == .fiveHour { return time }
        let f = DateFormatter()
        f.locale = Locale(identifier: pt(locale) ? "pt_BR" : "en_US")
        f.timeZone = zone
        f.dateFormat = "EEEE"
        return "\(f.string(from: date).replacingOccurrences(of: "-feira", with: "")) \(time)"
    }
}

// MARK: The chip and the sheet

private func dotColor(_ state: Team.State) -> Color {
    switch state {
    case .listening: Theme.brandLime
    case .working: Theme.warning
    case .off: Theme.mutedForeground
    }
}

private func statusText(_ mark: Team.Mark) -> String {
    switch mark.state {
    case .working: String(localized: "trabalhando")
    case .listening: String(localized: "ouvindo")
    case .off: mark.on ? String(localized: "offline") : String(localized: "desligado")
    }
}

/// An agent's tile (its client's colour, ✻) with its status dot, ringed in `ring`: 20 in the chip, 28 in the card.
private struct MarkTile: View {
    let mark: Team.Mark
    let size: CGFloat
    let ring: Color

    var body: some View {
        RoundedRectangle(cornerRadius: size < 24 ? 6 : 8)
            .fill(Theme.agentTile(mark.via))
            .frame(width: size, height: size)
            .overlay { Text("✻").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(Theme.agentGlyph(mark.via)) }
            .opacity(mark.state == .off ? 0.7 : 1)
            .overlay(alignment: .bottomTrailing) {
                Circle().fill(dotColor(mark.state)).frame(width: 8, height: 8)
                    .overlay(Circle().stroke(ring, lineWidth: 2))
                    .offset(x: 2, y: 2)
            }
    }
}

/// A person's agents on the right of their row, as one chip: the lead agent's mark (working, then listening, then off)
/// with its status dot, and a muted "+N" when there are more. No chip without agents. A tap opens `TeamAgentsSheet`.
struct TeamChip: View {
    let email: String
    let person: String
    let marks: [Team.Mark]
    let action: () -> Void

    var body: some View {
        if let lead = marks.first {
            let more = marks.count - 1
            Button(action: action) {
                HStack(spacing: 4) {
                    MarkTile(mark: lead, size: 20, ring: Theme.background)
                    if more > 0 { Text("+\(more)").font(.caption).monospacedDigit().foregroundStyle(Theme.mutedForeground) }
                }
                .padding(.leading, 4).padding(.trailing, more > 0 ? 6 : 4)
                .frame(height: 28)
                .overlay { if more > 0 { RoundedRectangle(cornerRadius: 6).stroke(Theme.border) } }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel([String(localized: "Agents de \(person)"), "\(marks.count)", "\(lead.title) \(statusText(lead))"].joined(separator: " · "))
            .accessibilityIdentifier(A11y.Pane.teamChip(email))
        }
    }
}

/// "Agents de <Nome> · N": the lead expanded (client · machine, status, account · plan · model, Uso with the pace tick
/// and projection, Contexto, machine · visto), the others compact with one line of 5h / Semana. Plan usage only comes
/// for your own agents (`mine`). No "Fazendo agora" (Pamela's last note on the mock).
struct TeamAgentsSheet: View {
    let email: String
    let person: String
    let marks: [Team.Mark]
    let mine: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Agents de \(person)").font(.title3.weight(.semibold)).lineLimit(1)
                    Text("· \(marks.count)").font(.title3).foregroundStyle(Theme.mutedForeground)
                }
                .padding(.leading, 4).padding(.bottom, 6)
                if let lead = marks.first { leadBlock(lead) }
                ForEach(marks.dropFirst()) { mark in
                    Divider().overlay(Theme.border)
                    compact(mark)
                }
            }
            .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 16)
        }
        .background(Theme.background)
        .accessibilityIdentifier(A11y.Pane.teamSheet(email))
    }

    private func head(_ mark: Team.Mark, ring: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            MarkTile(mark: mark, size: 28, ring: ring)
            VStack(alignment: .leading, spacing: 1) {
                Text(mark.title).font(.subheadline.weight(.medium)).lineLimit(1)
                muted([mark.provider, mark.machine].compactMap { $0 }.joined(separator: " · "))
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Circle().fill(dotColor(mark.state)).frame(width: 6, height: 6)
                Text(statusText(mark)).font(.caption)
            }
            .padding(.top, 2)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(A11y.Pane.teamStatus(mark.key))
        }
    }

    private func muted(_ text: String) -> some View {
        Text(text).font(.caption2).foregroundStyle(Theme.mutedForeground).lineLimit(1)
    }

    private func seen(_ mark: Team.Mark) -> String? {
        mark.seenAt.map { String(localized: "visto \(Date(timeIntervalSince1970: $0 / 1000).formatted(.relative(presentation: .named)))") }
    }

    private func leadBlock(_ mark: Team.Mark) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            head(mark, ring: Theme.muted)
            VStack(alignment: .leading, spacing: 10) {
                let plan = Team.planLine(mark)
                if !plan.isEmpty { muted(plan) }
                if let meters = Team.meters(mark.usage) { usage(meters) }
                if let pct = mark.context {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Contexto").font(.caption2).foregroundStyle(Theme.mutedForeground)
                            Spacer()
                            Text("\(pct)%").font(.caption2).monospacedDigit()
                        }
                        UsageBar(percent: Double(pct), pace: nil, track: Theme.background, fill: Theme.special)
                    }
                }
                let foot = [mark.machine, seen(mark)].compactMap { $0 }
                if !foot.isEmpty { muted(foot.joined(separator: " · ")) }
            }
            .padding(.leading, 38)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.muted))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Pane.teamLead(mark.key))
    }

    private func compact(_ mark: Team.Mark) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            head(mark, ring: Theme.background)
            if let meters = Team.meters(mark.usage) {
                mini(meters).padding(.leading, 38)
            } else {
                let fallback = [mine ? String(localized: "Sem uso informado") : nil, seen(mark)].compactMap { $0 }
                if !fallback.isEmpty { muted(fallback.joined(separator: " · ")).padding(.leading, 38) }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Pane.teamAgent(mark.key))
    }

    private func label(_ meter: Team.Meter) -> String {
        meter.window == .fiveHour ? String(localized: "5h") : String(localized: "Semana")
    }

    /// "Uso": each window's bar with the pace tick, when it resets and the projection (web AgentUsage, full).
    private func usage(_ meters: Team.Meters) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Uso").font(.caption2.weight(.semibold))
            ForEach(meters.meters, id: \.window) { m in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        muted([label(m), Team.resets(m).map { String(localized: "renova \($0)") }].compactMap { $0 }.joined(separator: " · "))
                        Spacer()
                        Text("\(m.pct)%").font(.caption2).monospacedDigit()
                    }
                    UsageBar(percent: Double(m.pct), pace: m.pace?.pace, track: Theme.background, fill: Theme.brandLime)
                    if let pace = m.pace {
                        Group {
                            switch pace {
                            case .left(_, let left): Text("No ritmo atual, sobra cerca de \(left)%")
                            case .on: Text("No ritmo")
                            case .out(_, let out): Text("No ritmo atual, acaba \(Team.outWhen(m.window, outMs: out))")
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(pace.isOut ? Theme.warning : Theme.foreground)
                        .accessibilityIdentifier(A11y.Pane.teamPace(m.window.rawValue))
                    }
                }
            }
        }
        .opacity(meters.stale ? 0.6 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Pane.teamUsage)
    }

    /// One line: 5h and Semana side by side, no reset and no projection (web AgentUsage `mini`).
    private func mini(_ meters: Team.Meters) -> some View {
        HStack(spacing: 16) {
            ForEach(meters.meters, id: \.window) { m in
                HStack(spacing: 6) {
                    muted(label(m))
                    UsageBar(percent: Double(m.pct), pace: m.pace?.pace, track: Theme.muted, fill: Theme.brandLime)
                    Text("\(m.pct)%").font(.caption2).monospacedDigit()
                }
                .frame(maxWidth: .infinity)
            }
        }
        .opacity(meters.stale ? 0.6 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Pane.teamUsage)
    }
}

private extension Team.Pace {
    var isOut: Bool { if case .out = self { true } else { false } }
}

/// A 4 pt bar filled to `percent`, with a 2×6 tick at `pace` (how much of the window has passed).
private struct UsageBar: View {
    let percent: Double
    let pace: Double?
    let track: Color
    let fill: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track).frame(height: 4)
                Capsule().fill(fill).frame(width: geo.size.width * min(1, max(0, percent / 100)), height: 4)
                if let pace {
                    RoundedRectangle(cornerRadius: 1).fill(Theme.foreground).frame(width: 2, height: 6)
                        .offset(x: geo.size.width * min(1, max(0, pace / 100)) - 1)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 6)
    }
}
