/// Accessibility identifiers used to drive the app from AXe and the UI tests.
///
/// Every interactive or assertable element gets one. Coordinate-based taps are
/// flaky; identifier-based taps are not. Adding a case here is part of adding a
/// view — the UI tests and the agent loop both address the UI through this list.
enum A11y {
    enum Auth {
        static let title = "auth.title"
        static let signIn = "auth.signIn"
        static let error = "auth.error"
        static let sessionEnded = "auth.sessionEnded"
    }

    /// "O que há de novo" (home.update-notes; Android `A11y.WhatsNew`).
    enum WhatsNew {
        static let sheet = "whatsNew.sheet"
        static let list = "whatsNew.list"
        static let close = "whatsNew.close"
        static let empty = "whatsNew.empty"
        static let failed = "whatsNew.failed"
        /// "Fechar", at the foot.
        static let done = "whatsNew.done"
    }

    /// Home: your rooms.
    enum Home {
        static let list = "home.list"
        static let switcher = "home.switcher"
        static let guide = "home.guide"
        static let tour = "home.tour"
        /// "Novidades" on Você: opens "O que há de novo" (home.update-notes).
        static let whatsNew = "home.whatsNew"
        static func call(_ roomID: String) -> String { "home.call.\(roomID)" }
        static let order = "home.order"
        static let organize = "home.organize"
        static func folder(_ id: String) -> String { "home.folder.\(id)" }
        static let folderName = "home.folder.name"
        static func folderCount(_ id: String) -> String { "home.folder.count.\(id)" }
        static let folderSave = "home.folder.save"
        static let folderSettings = "home.folder.settings"
        static let folderRead = "home.folder.read"
        static let folderRename = "home.folder.rename"
        static let folderDelete = "home.folder.delete"
        static let folderNameCancel = "home.folder.nameCancel"
        static func folderMore(_ id: String) -> String { "home.folder.more.\(id)" }
        /// navigation.favorites: the Favoritos folder on the rail, and "Favoritar sala" in a room's menu.
        static let favorites = "home.favorites"
        static let favorite = "home.room.favorite"
        /// "<Nome> excluída · Desfazer" and its button.
        static let folderDeleted = "home.folder.deleted"
        static let folderUndo = "home.folder.undo"
        static let reorder = "home.reorder"
        /// The room menu's "Mover para pasta" and its sheet's Cancelar.
        static let move = "home.move"
        static let moveCancel = "home.move.cancel"
        static let noFolders = "home.move.noFolders"
        static let moveUp = "home.move.up"
        static let moveDown = "home.move.down"
        static let moveNewFolder = "home.move.newFolder"
        static func moveTo(_ folder: String) -> String { "home.move.to.\(folder)" }
        static let moveOut = "home.move.out"
        static let switcherOpen = "home.switcher.open"
        static let switcherHome = "home.switcher.home"
        static let switcherWaits = "home.switcherWaits"
        static func switcherRoom(_ roomID: String) -> String { "home.switcher.room.\(roomID)" }
        static func row(_ roomID: String) -> String { "home.row.\(roomID)" }
        static func unread(_ roomID: String) -> String { "home.unread.\(roomID)" }
        static let loading = "home.loading"
        static let empty = "home.empty"
        static let error = "home.error"
        static let agents = "home.agents"
        static let signOut = "home.signOut"
        static let search = "home.search"
        static func searchRecent(_ room: String, _ thread: String) -> String { "home.searchRecent.\(room).\(thread)" }
        static let plus = "home.plus"
        static let newRoom = "home.newRoom"
        static let newRoomText = "home.newRoomText"
        static let newRoomCreate = "home.newRoomCreate"
        /// The home's notice (HomeModel.say), e.g. "Pedido enviado ao seu agent".
        static let notice = "home.notice"
        static let newMessage = "home.newMessage"
        /// "Novo comunicado" on the floating +, and its sheet (web broadcasts/BroadcastComposer).
        static let newBroadcast = "home.newBroadcast"
        /// "Comunicado para a sala" in a room's menu.
        static let roomBroadcast = "home.roomBroadcast"
        static let broadcastComposer = "home.broadcast"
        static let broadcastSearch = "home.broadcast.search"
        static let broadcastChips = "home.broadcast.chips"
        static let broadcastCount = "home.broadcast.count"
        static let broadcastExcluded = "home.broadcast.excluded"
        static let broadcastNext = "home.broadcast.next"
        static let broadcastTitle = "home.broadcast.title"
        static let broadcastBody = "home.broadcast.body"
        static let broadcastMode = "home.broadcast.mode"
        static let broadcastDue = "home.broadcast.due"
        static let broadcastSend = "home.broadcast.send"
        static let broadcastUndo = "home.broadcast.undo"
        static func broadcastAddPerson(_ email: String) -> String { "home.broadcast.add.\(email)" }
        static let newMessageSearch = "home.newMessageSearch"
        static let writeTo = "home.writeTo"
        static let requestSent = "home.requestSent"
        /// dms.group: "Criar grupo com N pessoas", and its hint while it needs one more person.
        static let createGroup = "home.createGroup"
        static let groupHint = "home.groupHint"
        static func addToGroup(_ email: String) -> String { "home.addToGroup.\(email)" }
        static func groupChip(_ email: String) -> String { "home.groupChip.\(email)" }
        static func groupFace(_ id: String) -> String { "home.groupFace.\(id)" }
        static let archived = "home.archived"
        static let archivedList = "home.archivedList"
        /// The archive's headings: rooms, then DMs and groups (dms.group).
        static let archivedRooms = "home.archivedRooms"
        static let archivedConversations = "home.archivedConversations"
        static func archivedRow(_ id: String) -> String { "home.archivedRow.\(id)" }
        static let company = "home.company"
        static let markRead = "home.markRead"
        /// A read room's "Marcar como não lida" (its main unread for you again).
        static let markUnread = "home.markUnread"
        static let edit = "home.edit"
        static let editTitle = "home.editTitle"
        static let editSave = "home.editSave"
        static let archive = "home.archive"
        static let leave = "home.leave"
        static let confirmLeave = "home.confirmLeave"
        static let confirmArchive = "home.confirmArchive"
        /// "Apagar sala" (owner only), its confirm and the alert when the server refuses.
        static let delete = "home.delete"
        static let confirmDelete = "home.confirmDelete"
        static let deleteError = "home.deleteError"
        static let userCenter = "home.userCenter"
        static func preview(_ id: String) -> String { "home.preview.\(id)" }
        static func waits(_ id: String) -> String { "home.waits.\(id)" }
        static func busy(_ id: String) -> String { "home.busy.\(id)" }
        static func online(_ id: String) -> String { "home.online.\(id)" }
        static func offline(_ id: String) -> String { "home.offline.\(id)" }
        static func request(_ email: String) -> String { "home.request.\(email)" }
        static func accept(_ email: String) -> String { "home.accept.\(email)" }
        static func decline(_ email: String) -> String { "home.decline.\(email)" }
        static func sent(_ email: String) -> String { "home.sent.\(email)" }
        static func person(_ email: String) -> String { "home.person.\(email)" }
        static func restore(_ id: String) -> String { "home.restore.\(id)" }
        static func join(_ id: String) -> String { "home.join.\(id)" }
        static func searchThread(_ id: String) -> String { "home.searchThread.\(id)" }
        static func searchMessage(_ id: Int) -> String { "home.searchMessage.\(id)" }
        /// A pasted link's row on top of the search (navigation.search-paste-link).
        static let searchLink = "home.searchLink"
        static func invite(_ id: String) -> String { "home.invite.\(id)" }
        /// The home's notices under the search (web #1484): Entrar and ✕ on an invite, a company room's card and Entrar,
        /// "Ver todos (N)" and "Salas da empresa · Ver todas (N)".
        static let notices = "home.notices"
        static func inviteJoin(_ id: String) -> String { "home.inviteJoin.\(id)" }
        static func inviteDecline(_ id: String) -> String { "home.inviteDecline.\(id)" }
        static func companyCard(_ id: String) -> String { "home.companyCard.\(id)" }
        static func companyJoin(_ id: String) -> String { "home.companyJoin.\(id)" }
        static let noticesMore = "home.noticesMore"
        static let companyMore = "home.companyMore"
        static func chip(_ id: String) -> String { "home.chip.\(id)" }
        /// A folder as a filter chip (WhatsApp's lists).
        static func folderChip(_ id: String) -> String { "home.chip.folder.\(id)" }
        /// "Arquivadas" over the list, as WhatsApp's.
        static let archivedEntry = "home.archivedEntry"
        /// ✓✓ before a line you wrote.
        static func sentMark(_ id: String) -> String { "home.sentMark.\(id)" }
    }

    /// Pra você.
    /// "Seus agents" of the Inbox: Agents and Uso e ritmo.
    enum InboxAgents {
        static let open = "inboxAgents.open"
        static let tabs = "inboxAgents.tabs"
        static let close = "inboxAgents.close"
        static func agent(_ id: String) -> String { "inboxAgents.agent.\(id)" }
        static func toggle(_ id: String) -> String { "inboxAgents.toggle.\(id)" }
        static func ligar(_ name: String) -> String { "inboxAgents.ligar.\(name)" }
        static func usage(_ key: String) -> String { "inboxAgents.usage.\(key)" }
        static func pace(_ key: String) -> String { "inboxAgents.pace.\(key)" }
    }

    enum Inbox {
        /// The Threads tab's pills (decocms/chat#1564) and each pill.
        static let pills = "inbox.pills"
        static func pill(_ id: String) -> String { "inbox.pill.\(id)" }
        static let list = "inbox.list"
        static let empty = "inbox.empty"
        static let more = "inbox.more"
        static let dismiss = "inbox.dismiss"
        static let copyLink = "inbox.copyLink"
        static let markDone = "inbox.markDone"
        static func item(_ id: String) -> String { "inbox.item.\(id)" }
        static func unread(_ id: String) -> String { "inbox.unread.\(id)" }
    }

    /// onboarding.welcome-chat (web welcome data-welcome-*).
    enum Onboarding {
        static let welcome = "onboarding.welcome"
        static func agent(_ kind: String) -> String { "onboarding.agent.\(kind)" }
        static let skip = "onboarding.skip"
        /// "Conectar depois" under the waiting card (web data-welcome-later).
        static let later = "onboarding.later"
        static let copyPrompt = "onboarding.copyPrompt"
        static let waiting = "onboarding.waiting"
        static let notShown = "onboarding.notShown"
        static let connect = "onboarding.connect"
        static func room(_ id: String) -> String { "onboarding.room.\(id)" }
        static func org(_ id: String) -> String { "onboarding.org.\(id)" }
        static let orgSearch = "onboarding.orgSearch"
        static let how = "onboarding.how"
        static let idea = "onboarding.idea"
        static let suggested = "onboarding.suggested"
        static let create = "onboarding.create"
        static func pick(_ id: String) -> String { "onboarding.pick.\(id)" }
        static let landing = "onboarding.landing"
        static let landingAgent = "onboarding.landingAgent"
        static let landingSkipped = "onboarding.landingSkipped"
        static let landingClose = "onboarding.landingClose"
        static let inviteCopy = "onboarding.inviteCopy"
        static let inviteEmail = "onboarding.inviteEmail"
    }

    /// Configurações, perfil, trava.
    enum Account {
        static let signOutAll = "account.signOutAll"
        static let confirmSignOutAll = "account.confirmSignOutAll"
        static let usage = "account.usage"
        static let limits = "account.limits"
        static let settings = "account.settings"
        static let done = "account.done"
        static let status = "account.status"
        static let photo = "account.photo"
        static let name = "account.name"
        static let handle = "account.handle"
        static let publicProfile = "account.public"
        static let theme = "account.theme"
        static let language = "account.language"
        static let faceID = "account.faceID"
        static let sound = "account.sound"
        static let email = "account.email"
        static let autoApprove = "account.autoApprove"
        static let notificationLevel = "account.notificationLevel"
        static let notifications = "account.notifications"
        static let notificationsAllow = "account.notificationsAllow"
        static let logins = "account.logins"
        static let profile = "account.profile"
        static let unlock = "account.unlock"
        static let version = "account.version"
    }

    /// A room opened from a link: access, invite, missing.
    /// profile.agent-card, profile.bot-card (web profile/AgentCard.svelte data-agent-*).
    enum Profile {
        static let agentCard = "profile.agentCard"
        static let agentFull = "profile.agentFull"
        static let agentAccount = "profile.agentAccount"
        static let agentState = "profile.agentState"
        static let agentSwitch = "profile.agentSwitch"
        static let agentTask = "profile.agentTask"
        static let agentOwner = "profile.agentOwner"
        static let botCreatedBy = "profile.botCreatedBy"
        static let botCreatedAt = "profile.botCreatedAt"
        static let manageBot = "profile.manageBot"
    }

    enum Gate {
        static let ask = "gate.ask"
        static let asked = "gate.asked"
        static let accept = "gate.accept"
        static let decline = "gate.decline"
        static let missing = "gate.missing"
    }

    /// composer.agent-ask (ComposerAsks.swift): your Claude's ask in the composer's place.
    enum ComposerAsk {
        static let card = "composerAsk.card"
        /// Under the card's buttons: "Não enviada · Tentar de novo", or "Não deu para fechar." (FailureLine).
        static let notSent = "composerAsk.notSent"
        static let close = "composerAsk.close"
        static let other = "composerAsk.other"
        static let count = "composerAsk.count"
        static let pill = "composerAsk.pill"
        static let previous = "composerAsk.previous"
        static let next = "composerAsk.next"
        static let reviewTab = "composerAsk.reviewTab"
        static let sendAll = "composerAsk.sendAll"
        static let confirm = "composerAsk.confirm"
        static let inputCode = "composerAsk.input.code"
        static let inputFields = "composerAsk.input.fields"
        static func inputField(_ index: Int) -> String { "composerAsk.input.field.\(index)" }
        static func tab(_ id: Int) -> String { "composerAsk.tab.\(id)" }
        static func reviewItem(_ id: Int) -> String { "composerAsk.reviewItem.\(id)" }
        static func option(_ i: Int) -> String { "composerAsk.option.\(i)" }
    }

    enum Interactive {
        /// A card's or permission's answer: "Enviando…", or "Não enviada · Tentar de novo" (AnswerStatusLine).
        static func answerSending(_ id: Int) -> String { "interactive.answerSending.\(id)" }
        static func answerNotSent(_ id: Int) -> String { "interactive.answerNotSent.\(id)" }
        static let history = "interactive.history"
        static let pollQuestion = "interactive.pollQuestion"
        static let pollPost = "interactive.pollPost"
        static let pollCreate = "interactive.pollCreate"
        static let workers = "interactive.workers"
        static let production = "interactive.production"
        static func option(_ id: Int, _ option: String) -> String { "interactive.option.\(id).\(option)" }
        static func other(_ id: Int) -> String { "interactive.other.\(id)" }
        static func vote(_ poll: String, _ i: Int) -> String { "interactive.vote.\(poll).\(i)" }
        static func voters(_ poll: String, _ i: Int) -> String { "interactive.voters.\(poll).\(i)" }
        static func closePoll(_ poll: String) -> String { "interactive.closePoll.\(poll)" }
        static let confirmClosePoll = "interactive.confirmClosePoll"
        static func card(_ id: Int) -> String { "interactive.card.\(id)" }
        static func chart(_ id: Int) -> String { "interactive.chart.\(id)" }
        static func button(_ id: Int, _ label: String) -> String { "interactive.button.\(id).\(label)" }
        static func link(_ id: Int, _ label: String) -> String { "interactive.link.\(id).\(label)" }
        static func seen(_ email: String) -> String { "interactive.seen.\(email)" }
        static func footer(_ id: Int) -> String { "interactive.footer.\(id)" }
        /// "Pedir de novo" under your request an agent stopped on: its "– X parou" line, the button, and "Ligar X".
        static func resumeLine(_ id: Int, _ agent: String) -> String { "interactive.resume.line.\(id).\(agent)" }
        static func resumeAsk(_ id: Int, _ agent: String) -> String { "interactive.resume.ask.\(id).\(agent)" }
        static func resumeTurnOn(_ id: Int, _ agent: String) -> String { "interactive.resume.turnOn.\(id).\(agent)" }
        static func embed(_ id: String) -> String { "interactive.embed.\(id)" }
        static func pollOption(_ i: Int) -> String { "interactive.pollOption.\(i)" }
        static func mention(_ email: String) -> String { "interactive.mention.\(email)" }
        static func threadMention(_ id: String) -> String { "interactive.threadMention.\(id)" }
        static func call(_ id: Int) -> String { "interactive.call.\(id)" }
        static let actionHistory = "interactive.actionHistory"
    }

    enum Forward {
        static let text = "forward.text"
        static let send = "forward.send"
        static let search = "forward.search"
        static func room(_ id: String) -> String { "forward.room.\(id)" }
    }

    enum Agents {
        static func pick(_ machine: String, _ kind: String) -> String { "agents.pick.\(machine).\(kind)" }
        static func rename(_ key: String) -> String { "agents.rename.\(key)" }
        static func remove(_ key: String) -> String { "agents.remove.\(key)" }
        /// "Seus agents" (decocms/chat#1616): an agent's row, its status line, its one button, and the header's counts.
        static func row(_ id: String) -> String { "agents.row.\(id)" }
        static func status(_ id: String) -> String { "agents.status.\(id)" }
        static func action(_ id: String) -> String { "agents.action.\(id)" }
        static let summary = "agents.summary"
        static let renameField = "agents.renameField"
        static let renameSave = "agents.renameSave"
        static let removeConfirm = "agents.removeConfirm"
        static let state = "agents.state"
        static let toggle = "agents.toggle"
        static let add = "agents.add"
        static let copySetup = "agents.copySetup"
        /// "Adicionar agent" → Computador: the onboarding's prompt line's "Copiar prompt" (decocms/chat#1657).
        static let copyPrompt = "agents.copyPrompt"
        /// The prompt's one line (PromptLine), wherever it shows.
        static let promptLine = "agents.promptLine"
        static let limits = "agents.limits"
        static let place = "agents.place"
        static let name = "agents.name"
        static let create = "agents.create"
        static let grants = "agents.grants"
        static func delivery(_ id: String) -> String { "agents.delivery.\(id)" }
        static func queued(_ id: Int) -> String { "agents.queued.\(id)" }
        static func dismiss(_ id: Int) -> String { "agents.dismiss.\(id)" }
        /// system.unconfirmed: the queue's unconfirmed dismiss and its "Conferi o estado atual".
        static let unconfirmed = "agents.queue.unconfirmed"
        static let reviewed = "agents.queue.reviewed"
        static func revoke(_ id: String) -> String { "agents.revoke.\(id)" }
    }

    enum Sandboxes {
        static let create = "sandboxes.create"
        static let logView = "sandboxes.logView"
        static let input = "sandboxes.input"
        static let key = "sandboxes.key"
        static let saveKey = "sandboxes.saveKey"
        static let token = "sandboxes.token"
        static let saveToken = "sandboxes.saveToken"
        static let notice = "sandboxes.notice"
        static let confirmRemove = "sandboxes.confirmRemove"
        static let cloud = "sandboxes.cloud"
        static let room = "sandboxes.room"
        static func credential(_ kind: String) -> String { "sandboxes.credential.\(kind)" }
        static func removeCredential(_ kind: String) -> String { "sandboxes.removeCredential.\(kind)" }
        static func setup(_ id: String) -> String { "sandboxes.setup.\(id)" }
        static func state(_ id: String) -> String { "sandboxes.state.\(id)" }
        static func cost(_ id: String) -> String { "sandboxes.cost.\(id)" }
        static func power(_ id: String) -> String { "sandboxes.power.\(id)" }
        static func log(_ id: String) -> String { "sandboxes.log.\(id)" }
        static func terminal(_ id: String) -> String { "sandboxes.terminal.\(id)" }
    }

    enum Apps {
        static let web = "apps.web"
        static let reload = "apps.reload"
        static let expand = "apps.expand"
        static let closeFull = "apps.closeFull"
        static let closeDocument = "apps.closeDocument"
        static let connect = "apps.connect"
        static let connectSave = "apps.connectSave"
        static let url = "apps.url"
        static let confirmRemove = "apps.confirmRemove"
        static func room(_ name: String) -> String { "apps.room.\(name)" }
        static func app(_ cid: String, _ tool: String) -> String { "apps.app.\(cid).\(tool)" }
        static func signin(_ cid: String) -> String { "apps.signin.\(cid)" }
        static let signinWeb = "apps.signinWeb"
        static func remove(_ cid: String) -> String { "apps.remove.\(cid)" }

        static let shareClose = "apps.share.close"
        static let shareCopy = "apps.share.copy"
        static let sharePublish = "apps.share.publish"
        static let shareRetry = "apps.share.retry"
        static let shareRevoke = "apps.share.revoke"
        static func share(_ file: String, placement: String) -> String { "apps.share.\(placement).\(file)" }
    }

    enum Files {
        static let upload = "files.upload"
        static let up = "files.up"
        static let pinLink = "files.pinLink"
        static let pinURL = "files.pinURL"
        static let pinURLRule = "files.pinURL.rule"
        static let pinSave = "files.pinSave"
        static let pinTitle = "files.pinTitle"
        static let text = "files.text"
        static let sourceToggle = "files.sourceToggle"
        static let close = "files.close"
        static func tab(_ id: String) -> String { "files.tab.\(id)" }
        static func folder(_ name: String) -> String { "files.folder.\(name)" }
        static func versions(_ name: String) -> String { "files.versions.\(name)" }
        /// "Fixar na lateral" / "Desafixar" on a file of the list.
        static func pin(_ id: String) -> String { "files.pin.\(id)" }
        /// The pin mark on a pinned file's row.
        static func pinned(_ id: String) -> String { "files.pinned.\(id)" }
    }

    enum Doc {
        static let editor = "doc.editor"
        static let liveEditor = "doc.liveEditor"
        static let liveStatus = "doc.liveStatus"
        static let unsaved = "doc.unsaved"
        static let unsavedUse = "doc.unsaved.use"
        static let unsavedCopy = "doc.unsaved.copy"
        static let unsavedDiscard = "doc.unsaved.discard"
        static let done = "doc.done"
        static let edit = "doc.edit"
        static let copy = "doc.copy"
        static let versions = "doc.versions"
        static let expand = "doc.expand"
        static let exitFull = "doc.exitFull"
        static let menu = "doc.menu"
        static let mermaid = "doc.mermaid"
        static let card = "doc.card"
        static let tableCards = "doc.table.cards"
        static let tableGrid = "doc.table.grid"
        static let tableCard = "doc.table.card"
        static let appSize = "doc.appSize"
        static let oldVersion = "doc.oldVersion"
        static let oldVersionTitle = "doc.oldVersionTitle"
        static let oldVersionChat = "doc.oldVersionChat"
        static let restore = "doc.restore"
        static let confirmRestore = "doc.confirmRestore"
        static let backToLive = "doc.backToLive"
        static let live = "doc.live"
        static func app(_ name: String) -> String { "doc.app.\(name)" }
        static func version(_ id: Int) -> String { "doc.version.\(id)" }
    }

    enum Tasks {
        static let new = "tasks.new"
        static let open = "tasks.open"
        static let add = "tasks.add"
        static let progress = "tasks.progress"
        static let title = "tasks.title"
        static let owner = "tasks.owner"
        static let due = "tasks.due"
        static let delete = "tasks.delete"
        static let save = "tasks.save"
        static func toggle(_ id: String) -> String { "tasks.toggle.\(id)" }
        static func row(_ id: String) -> String { "tasks.row.\(id)" }
    }

    /// The room's panes.
    /// A room's thread's foot bar (web `data-phone-thread-bar`): Doc · Apps · Chat · Busca · Mais. Doc, Busca and Mais
    /// keep the top bar's ids (Pane.doc, Pane.open("search"), Pane.more), as the web keeps its data attributes.
    enum ThreadBar {
        static let bar = "threadBar"
        static let threads = "threadBar.threads"
        static let chat = "threadBar.chat"
        static let link = "threadBar.link"
        static let call = "threadBar.call"
        /// Escada: the back slot (‹ where you came from), the thread's Tarefas and Mais.
        static let back = "threadBar.back"
        static let tasks = "threadBar.tasks"
        static let more = "threadBar.more"
    }

    enum Pane {
        static let doc = "pane.open.doc"
        /// room-shell.focus-peek: the line over the foot bar while Doc covers the chat.
        static let focusPeek = "pane.focusPeek"
        static let people = "pane.open.people"
        static let more = "pane.more"
        static let docText = "pane.docText"
        static let inviteEmail = "pane.inviteEmail"
        static let invite = "pane.invite"
        static let orgOpen = "pane.orgOpen"
        static let confirmRemove = "pane.confirmRemove"
        static let searchField = "pane.searchField"
        static let searchMore = "pane.searchMore"
        static let searchEmpty = "pane.searchEmpty"
        static let deleteDecision = "pane.deleteDecision"
        static let confirmDeleteDecision = "pane.confirmDeleteDecision"
        static let newReminder = "pane.newReminder"
        static let addBot = "pane.addBot"
        static let confirmRemoveBot = "pane.confirmRemoveBot"
        static let botName = "pane.botName"
        static let botURL = "pane.botURL"
        static let botSave = "pane.botSave"
        static let botDone = "pane.botDone"
        static func bot(_ id: String) -> String { "pane.bot.\(id)" }
        static func removeBot(_ id: String) -> String { "pane.removeBot.\(id)" }
        static let reminderName = "pane.reminderName"
        static let reminderText = "pane.reminderText"
        static let saveReminder = "pane.saveReminder"
        static let editReminder = "pane.editReminder"
        static let confirmDeleteReminder = "pane.confirmDeleteReminder"
        static func open(_ pane: String) -> String { "pane.open.\(pane)" }
        static func view(_ pane: String) -> String { "pane.view.\(pane)" }
        static func person(_ email: String) -> String { "pane.person.\(email)" }
        static func personMenu(_ email: String) -> String { "pane.personMenu.\(email)" }
        static func dm(_ email: String) -> String { "pane.dm.\(email)" }
        static func remove(_ email: String) -> String { "pane.remove.\(email)" }
        static func guest(_ email: String) -> String { "pane.guest.\(email)" }
        static func guestMenu(_ email: String) -> String { "pane.guestMenu.\(email)" }
        static func allow(_ email: String) -> String { "pane.allow.\(email)" }
        /// A person's agent chip in Pessoas and the sheet it opens (design "B"; chat-android A11y.Pane).
        static let teamUsage = "pane.teamUsage"
        static func teamChip(_ email: String) -> String { "pane.teamChip.\(email)" }
        static func teamSheet(_ email: String) -> String { "pane.teamSheet.\(email)" }
        static func teamLead(_ key: String) -> String { "pane.teamLead.\(key)" }
        static func teamAgent(_ key: String) -> String { "pane.teamAgent.\(key)" }
        static func teamStatus(_ key: String) -> String { "pane.teamStatus.\(key)" }
        static func teamPace(_ window: String) -> String { "pane.teamPace.\(window)" }
        static func file(_ id: String) -> String { "pane.file.\(id)" }
        static func pin(_ id: String) -> String { "pane.pin.\(id)" }
        static func decision(_ id: Int) -> String { "pane.decision.\(id)" }
        static func reminder(_ id: String) -> String { "pane.reminder.\(id)" }
        /// "Peça pro seu Claude" on an empty pane: the ask goes to the composer, not sent.
        static let askClaude = "pane.askClaude"
        static func decisionDay(_ key: String) -> String { "pane.decisionDay.\(key)" }
        static func reminderOn(_ id: String) -> String { "pane.reminderOn.\(id)" }
        static func reminderDelete(_ id: String) -> String { "pane.reminderDelete.\(id)" }
        static func reminderError(_ id: String) -> String { "pane.reminderError.\(id)" }
        static func searchPerson(_ email: String) -> String { "pane.searchPerson.\(email)" }
        static func searchHit(_ id: Int) -> String { "pane.searchHit.\(id)" }
    }

    /// Calls (call.*).
    enum Call {
        static let start = "call.start"
        static let startPlain = "call.startPlain"
        static let join = "call.join"
        static let stage = "call.stage"
        static let minimize = "call.minimize"
        static let recording = "call.recording"
        static let mic = "call.mic"
        static let camera = "call.camera"
        static let hangUp = "call.hangUp"
        static let more = "call.more"
        static let output = "call.output"
        static let strip = "call.strip"
        static let ring = "call.ring"
        static let decline = "call.decline"
        static let answer = "call.answer"
        static func tile(_ email: String) -> String { "call.tile.\(email)" }
        static func silence(_ email: String) -> String { "call.silence.\(email)" }
        static func silenced(_ email: String) -> String { "call.silenced.\(email)" }
        static func line(_ id: Int) -> String { "call.line.\(id)" }
        static func ringing(_ id: Int) -> String { "call.ringing.\(id)" }
        static func lineDecline(_ id: Int) -> String { "call.line.decline.\(id)" }
        static func lineAnswer(_ id: Int) -> String { "call.line.answer.\(id)" }
    }

    /// onboarding.tour (Tour.swift; web Tour.svelte `data-tour-*`).
    enum Tour {
        static func card(_ id: String) -> String { "tour.card.\(id)" }
        static let progress = "tour.progress"
        static let skip = "tour.skip"
        static let back = "tour.back"
        static let next = "tour.next"
    }

    /// chat's summary of the day in the smart Inbox (InboxBriefView; web SmartBrief `data-brief-*`).
    enum Brief {
        static func root(_ id: Int) -> String { "brief.\(id)" }
        static let headline = "brief.headline"
        /// "Feito aqui: …" under "Triar agora".
        static let handled = "brief.handled"
        static func need(_ key: String) -> String { "brief.need.\(key)" }
        /// "voltou: …" on a need that came back.
        static func backChip(_ key: String) -> String { "brief.need.back.\(key)" }
        /// A box's "+N mais" (needs | done | stuck).
        static func more(_ box: String) -> String { "brief.more.\(box)" }
        static let doneList = "brief.done.list"
        static let conclude = "brief.conclude"
        static func done(_ key: String) -> String { "brief.done.\(key)" }
        static func stuck(_ key: String) -> String { "brief.stuck.\(key)" }
        static func remind(_ key: String) -> String { "brief.remind.\(key)" }
        static let remindCancel = "brief.remind.cancel"
        static let remindSend = "brief.remind.send"
        /// A row's long-press menu.
        static let menuOpen = "brief.menu.open"
        static let menuConclude = "brief.menu.conclude"
        static let menuSnooze = "brief.menu.snooze"
        static let menuDismiss = "brief.menu.dismiss"
        static let menuKeep = "brief.menu.keep"
        /// "Dispensar N paradas…" and its list.
        static let sweepOpen = "brief.sweep.open"
        static let sweep = "brief.sweep"
        static func sweepRow(_ key: String) -> String { "brief.sweep.row.\(key)" }
        static let sweepCancel = "brief.sweep.cancel"
        static let sweepConfirm = "brief.sweep.confirm"
        static let triage = "brief.triage"
        /// "Feito hoje: N · N esperando" beside "Continuar triagem", and "Feito hoje: N" in "Tudo em dia".
        static let doneToday = "brief.doneToday"
        /// "Desfazer" for 5 s (BriefUndoBar), over the summary and over the triage.
        static let undoBar = "brief.undo.bar"
        static let undoText = "brief.undo.text"
        static let undo = "brief.undo"
        static let undoClose = "brief.undo.close"
        /// "N dispensadas · ver", "Dispensadas hoje" and "Ver as dispensadas" in "Tudo em dia".
        static let dismissedOpen = "brief.dismissed.open"
        static let dismissed = "brief.dismissed"
        static let dismissedClose = "brief.dismissed.close"
        static let dismissedLink = "brief.dismissed.link"
        static func dismissedRow(_ key: String) -> String { "brief.dismissed.row.\(key)" }
        static func bringBack(_ key: String) -> String { "brief.bringBack.\(key)" }
        /// The end: "Tudo em dia" (card), or its one line once seen.
        static let end = "brief.end"
        static let endLine = "brief.end.line"
        static let counts = "brief.end.counts"
        static let next = "brief.end.next"
        static let back = "brief.back"
        static let error = "brief.error"
    }

    /// "Triar agora" as a focus mode (TriageFocusView; web TriageFocus.svelte `data-triage-*`).
    enum Triage {
        static let root = "triage.focus"
        static let exit = "triage.exit"
        static let open = "triage.open"
        /// "Feito hoje: N · N esperando".
        static let position = "triage.position"
        static func item(_ key: String) -> String { "triage.item.\(key)" }
        static let stamp = "triage.stamp"
        /// "voltou: nova resposta" (it came back after you acted on it), or why a dismissed thread came back.
        static let answered = "triage.answered"
        static let back = "triage.back"
        /// "Não deu para salvar." on an item whose last action the server refused.
        static let unsaved = "triage.unsaved"
        static let title = "triage.title"
        static let summary = "triage.summary"
        static let files = "triage.files"
        static let thread = "triage.thread"
        /// "Mensagens anteriores estão na thread", at the top of what loaded.
        static let older = "triage.older"
        static let conclude = "triage.key.e"
        static let snooze = "triage.key.s"
        static func snoozeOption(_ n: Int) -> String { "triage.snooze.\(n)" }
        static let snoozeDay = "triage.snooze.day"
        static let snoozeConfirm = "triage.snooze.confirm"
        static let reply = "triage.key.r"
        static let replyField = "triage.reply.field"
        static let replySend = "triage.reply.send"
        static let replyCancel = "triage.reply.cancel"
        /// The reply: the room's composer for the item, its row and its states.
        static let replyArea = "triage.reply"
        static let replySending = "triage.reply.sending"
        static let replyStamp = "triage.reply.stamp"
        static let replyRetry = "triage.reply.retry"
        static let replyDiscard = "triage.reply.discard"
        static let dismiss = "triage.key.d"
        static func suggestion(_ index: Int) -> String { "triage.suggestion.\(index)" }
        static let keep = "triage.key.m"
    }

    /// Inside one room.
    /// The warnings standard's inline failure line (FailureLine) and its "Tentar de novo".
    enum Failure {
        static let line = "failure.line"
        static let retry = "failure.retry"
    }

    /// "Ícone da sala" (navigation.room-icon-picker), its banner (room-shell.icon-hint) and Nova sala's row
    /// (home.new-room-icon).
    enum RoomIcon {
        static let sheet = "roomIcon.sheet"
        static let title = "roomIcon.title"
        static let state = "roomIcon.state"
        static let agent = "roomIcon.agent"
        static let agentAsk = "roomIcon.agentAsk"
        static let agentOn = "roomIcon.agentOn"
        static func idea(_ at: Int) -> String { "roomIcon.idea.\(at)" }
        static let more = "roomIcon.more"
        static let upload = "roomIcon.upload"
        static let remove = "roomIcon.remove"
        static let issue = "roomIcon.issue"
        static let save = "roomIcon.save"
        static let cancel = "roomIcon.cancel"
        static let hint = "roomIcon.hint"
        static let hintOpen = "roomIcon.hintOpen"
        static let hintClose = "roomIcon.hintClose"
        static let newRoomRow = "roomIcon.newRoomRow"
        static let editRow = "roomIcon.editRow"
    }

    enum Room {
        /// The threads panel's top bar (decocms/chat#1564): its search, its + (Nova thread) and the pills.
        static let threadsSearch = "room.threadsSearch"
        static let newThread = "room.newThread"
        static let newThreadField = "room.newThreadField"
        static let newThreadSend = "room.newThreadSend"
        static func threadPill(_ id: String) -> String { "room.threadPill.\(id)" }
        /// chat.unread-divider: "N mensagens não lidas" over the first unread message (web UnreadDivider.svelte).
        static let unreadDivider = "room.unreadDivider"
        /// chat.new-messages-pill: ↓ to the newest message, and @ to your next unread mention (web JumpToLatest.svelte).
        static let latest = "room.latest"
        static let mentionNext = "room.mentionNext"
        /// WhatsApp-like bubbles: the bubble, its time, and ✓✓ on yours (sent / read).
        /// chat.system-lines: a run of system lines' row (web SystemLine.svelte), its popover and each line in it.
        static func systemLine(_ id: Int) -> String { "room.systemLine.\(id)" }
        static let systemPopover = "room.systemPopover"
        static func systemEvent(_ id: Int) -> String { "room.systemEvent.\(id)" }
        static func bubble(_ id: Int) -> String { "room.bubble.\(id)" }
        static func stamp(_ id: Int) -> String { "room.stamp.\(id)" }
        static func checksSent(_ id: Int) -> String { "room.checks.sent.\(id)" }
        static func checksRead(_ id: Int) -> String { "room.checks.read.\(id)" }
        static let dayPill = "room.dayPill"
        /// chat.day-pill: the floating day at the top of the chat while you scroll (Android `A11y.Chat.DAY_PILL`).
        static let dayPillFloating = "room.dayPill.floating"
        static let timeline = "room.timeline"
        static let welcome = "room.welcome"
        static let artifact = "room.artifact"
        static let backToMain = "room.backToMain"
        /// The bar's ← in the main thread ("Suas salas"), and the room's name before the thread's in a thread.
        static let back = "room.back"
        static let crumb = "room.crumb"
        /// dms.group: the group's faces in the bar.
        static let groupFace = "room.groupFace"
        static func quote(_ label: String) -> String { "room.quote.chip.\(label)" }
        /// composer.drafts (web OrphanDrafts.svelte): the strip of drafts whose thread is gone, a draft's review and
        /// its buttons.
        static let orphans = "room.orphans"
        static func orphan(_ thread: String) -> String { "room.orphan.\(thread)" }
        static let orphanText = "room.orphanText"
        static let orphanCopy = "room.orphanCopy"
        static let orphanDiscard = "room.orphanDiscard"
        static func audioPlay(_ id: String) -> String { "room.audio.\(id)" }
        static func videoPlay(_ id: String) -> String { "room.video.\(id)" }
        static let artifactOpen = "room.artifact.open"
        static let welcomeNext = "room.welcome.next"
        static let welcomeBack = "room.welcome.back"
        static let welcomeCopy = "room.welcome.copy"
        static let composer = "room.composer"
        static let receiveOnly = "room.receiveOnly"
        static let waitPill = "room.waitPill"
        /// composer.wait-done, a task of yours in review (Pedido de ok): the chip that goes to the agent's ask.
        static let reviewChip = "room.reviewChip"
        static let messageFold = "room.messageFold"
        static func tweet(_ id: String) -> String { "room.tweet.\(id)" }
        static let waitClose = "room.waitClose"
        static let waitUndo = "room.waitUndo"
        static func waitCard(_ ref: String) -> String { "room.waitCard.\(ref)" }
        static func waitAction(_ i: Int) -> String { "room.waitAction.\(i)" }
        /// inbox.agent-off-composer: the bar in the Inbox composer's place, and its Ligar.
        static let agentOff = "room.agentOff"
        static let agentOn = "room.agentOn"
        /// inbox.chat-room: chat's marks in the Inbox, "Aviso oficial" and "só você vê".
        static func chatNotice(_ id: Int) -> String { "room.chatNotice.\(id)" }
        static func chatPrivate(_ id: Int) -> String { "room.chatPrivate.\(id)" }
        static let send = "room.send"
        static let presence = "room.presence"
        static let title = "room.title"
        /// A room's thread: the room's icon in the top bar, the link to its threads list (web RoomCrumbLink).
        static let threadsLink = "room.threadsLink"
        static let threads = "room.threads"
        static let threadLink = "room.threadLink"
        static let copyThreadLink = "room.copyThreadLink"
        static let threadDoneMenu = "room.threadDoneMenu"
        /// A broadcast's thread (Broadcast.swift): its card at the top, its Feito/Ciente button and the done line.
        static let broadcastCard = "room.broadcast.card"
        /// dms.broadcasts: the sender's tracking card in the Inbox and its "Ver todos" (web BroadcastTracker/Panel).
        static func broadcastTrack(_ id: String) -> String { "room.broadcast.track.\(id)" }
        static let broadcastTrackCounts = "room.broadcast.track.counts"
        static let broadcastTrackAll = "room.broadcast.track.all"
        static let broadcastTrackNudge = "room.broadcast.track.nudge"
        static let broadcastTrackClose = "room.broadcast.track.close"
        static let broadcastTrackClosed = "room.broadcast.track.closed"
        static let broadcastPanel = "room.broadcast.panel"
        static let broadcastEmpty = "room.broadcast.empty"
        static let broadcastUndismissUndo = "room.broadcast.dismiss.undo"
        static func broadcastFilter(_ f: String) -> String { "room.broadcast.filter.\(f)" }
        static func broadcastPerson(_ email: String) -> String { "room.broadcast.person.\(email)" }
        static func broadcastDismiss(_ email: String) -> String { "room.broadcast.dismiss.\(email)" }
        static let broadcastDone = "room.broadcast.done"
        /// "Marcar como feito" / "Ciente" on a broadcast's thread card in the DM (web data-thread-card-done).
        static func broadcastCardDone(_ id: String) -> String { "room.broadcast.card-done.\(id)" }
        static let broadcastEnd = "room.broadcast.end"
        static let threadTabs = "room.threadTabs"
        /// The phone's threads panel (web #1481) and its list's foot, which loads the next page.
        static let threadsPanel = "room.threadsPanel"
        static let threadsMore = "room.threadsMore"
        /// The panel's ←: back to the chat.
        static let closeThreads = "room.closeThreads"
        static let older = "room.older"
        static let replyBar = "room.replyBar"
        static let unsent = "room.unsent"
        static let discardUnsent = "room.discardUnsent"
        static let actionReply = "room.action.reply"
        static let actionCopyText = "room.action.copyText"
        static let actionCopyLink = "room.action.copyLink"
        static let actionThread = "room.action.thread"
        static let actionOpenThread = "room.action.openThread"
        static let actionSelect = "room.action.select"
        static let actionForward = "room.action.forward"
        static let actionEdit = "room.action.edit"
        static let actionDelete = "room.action.delete"
        static let confirmDelete = "room.confirmDelete"
        static let editBar = "room.editBar"
        static let undoThread = "room.undoThread"
        static let selectionBar = "room.selectionBar"
        static let copySelection = "room.copySelection"
        static let forwardSelection = "room.forwardSelection"
        static let attach = "room.attach"
        static let emoji = "room.emoji"
        static let dictate = "room.dictate"
        static let threadEnd = "room.threadEnd"
        static func attachment(_ id: String) -> String { "room.attachment.\(id)" }
        static func file(_ id: String) -> String { "room.file.\(id)" }
        static let status = "room.status"
        static let skeleton = "room.skeleton"
        static let lost = "room.lost"
        static let start = "room.start"
        static let notice = "room.notice"
        /// The warnings standard's snackbar (Snack.swift) over the conversation, above the composer, and its
        /// "Tentar de novo".
        static let snack = "room.snack"
        static let snackRetry = "room.snackRetry"
        /// The snackbar's ✕.
        static let snackDismiss = "room.snackDismiss"
        /// The connection's status chip (ds-aviso): "Reconectando…", "Sem conexão · Tentar de novo", "Conectado".
        static let link = "room.link"
        static let linkRetry = "room.linkRetry"
        /// room-sidebar.kill-thread: the notice's "Desfazer"; the thread sheet's copy of the notice and its button.
        static let noticeUndo = "room.noticeUndo"
        static let threadsNotice = "room.threadsNotice"
        static let threadsNoticeUndo = "room.threadsNoticeUndo"
        /// room-sidebar.kill-thread: "Deletar thread" in a row's long press, and in the open thread's ⋮.
        static func killThread(_ epic: String) -> String { "room.killThread.\(epic)" }
        static let killThreadMenu = "room.killThreadMenu"
        /// room-shell.rename-thread: the ⋮ item, and the dialog's field and Salvar.
        static let renameThread = "room.renameThread"
        static let renameField = "room.renameField"
        static let renameSave = "room.renameSave"
        static func threadCard(_ epic: String) -> String { "room.threadCard.\(epic)" }
        /// A thread menu's "Renomear thread" and its one read item ("Marcar como lida" / "Marcar como não lida"): a
        /// row's long press, a card's, and the open thread's ⋮.
        static func threadRename(_ epic: String) -> String { "room.threadRename.\(epic)" }
        static func threadRead(_ epic: String) -> String { "room.threadRead.\(epic)" }
        static func threadCardRename(_ epic: String) -> String { "room.threadCardRename.\(epic)" }
        static func threadCardRead(_ epic: String) -> String { "room.threadCardRead.\(epic)" }
        static let threadReadMenu = "room.threadReadMenu"
        /// room-sidebar.thread-card-news: the card's "N novas" pill (web `data-thread-card-news`).
        static func threadCardNews(_ epic: String) -> String { "room.threadCardNews.\(epic)" }
        /// A thread card's long press (web ThreadCards ThreadMenu): the link, "Não tenho interesse", "Deletar thread".
        static func threadCardCopyLink(_ epic: String) -> String { "room.threadCardCopyLink.\(epic)" }
        static func threadCardDismiss(_ epic: String) -> String { "room.threadCardDismiss.\(epic)" }
        static func threadCardKill(_ epic: String) -> String { "room.threadCardKill.\(epic)" }
        /// The thread list's long-press "Não tenho interesse" (web ThreadMenu `data-thread-menu-dismiss`).
        static func threadDismiss(_ epic: String) -> String { "room.threadDismiss.\(epic)" }
        static func threadWaits(_ epic: String) -> String { "room.threadWaits.\(epic)" }
        static func threadDone(_ epic: String) -> String { "room.threadDone.\(epic)" }
        /// The thread list's long-press "Copiar link da thread" (the room's 🔗 chip, `threadLink`, has the same label).
        static func threadCopyLink(_ epic: String) -> String { "room.threadCopyLink.\(epic)" }
        static func suggestion(_ i: Int) -> String { "room.suggestion.\(i)" }
        static let suggestionAccept = "room.suggestionAccept"
        static let suggestionDismiss = "room.suggestionDismiss"
        static let resend = "room.resend"
        static let typing = "room.typing"
        static func thread(_ id: String) -> String { "room.thread.\(id)" }
        static func message(_ id: Int) -> String { "room.message.\(id)" }
        static func quote(_ id: Int) -> String { "room.quote.\(id)" }
        static func avatar(_ id: Int) -> String { "room.avatar.\(id)" }
        static func botTag(_ id: Int) -> String { "room.botTag.\(id)" }
        static func sentVia(_ id: Int) -> String { "room.sentVia.\(id)" }
        static func reaction(_ id: Int, _ emoji: String) -> String { "room.reaction.\(id).\(emoji)" }
    }
}
