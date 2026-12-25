import SwiftUI
import Supabase
import Network

/// The team's voice rooms. Everyone sees who is in which; joining needs no ringing.
enum Rooms {
    static let numbers = [1, 2, 3]
    static func name(_ number: Int) -> String { "Room \(number)" }
}

/// My connection to one room. `connected` never includes me.
/// One message on the "hands" channel: "raise" (with when it went up) or "lower".
struct HandMessage: Codable {
    var t: String
    var at: Double?
}

struct CallState: Equatable {
    var room: String
    var number: Int
    var connected: Set<UUID> = []
    /// Still joining the audio room.
    var isConnecting = true
}

/// A teammate is calling me to a room.
struct IncomingRing: Equatable {
    let from: UUID
    let fromName: String
    let roomNumber: Int
    /// Identifies this call, so the caller's repeats don't ring twice (nil from older builds).
    var callID: String?
}

/// Sent between teammates over the team channel. Kinds this build doesn't know
/// (from older builds) fail to decode and are skipped.
struct CallSignal: Codable {
    enum Kind: String, Codable {
        /// "Come to this room" (with a room number).
        case ring
        /// The caller stopped calling.
        case cancel
        /// Replies to a call: declined, and "on Do Not Disturb".
        case decline, busy
        /// "Your call reached me and I'm ringing" (sent for every ring, repeats too).
        case ringing
    }
    let kind: Kind
    let from: UUID
    let to: UUID
    let room: String
    let name: String
    var roomNumber: Int?
    /// One id per call. The caller repeats the ring until it hears "ringing", so a
    /// message lost on a stale connection doesn't leave the other side silent.
    var callID: String?
}

/// What the `livekit-token` function returns.
private struct CallPass: Decodable {
    let token: String
    let url: String
}

enum Phase: Equatable {
    case needsConfig
    case loading
    /// No team yet: ask for a name and whether to start or join a team.
    case welcome
    case inTeam
}

@MainActor
final class TeamStore: ObservableObject {
    // Account
    @Published var phase: Phase = .loading
    @Published var me: Teammate?
    @Published var teammates: [Teammate] = []
    @Published var teamCode: String?
    @Published var errorMessage: String?
    /// The "change my name" field is showing in the panel.
    @Published var isEditingName = false
    /// The ringtone list is showing in place of the rooms and teammates.
    @Published var isChoosingRingtone = false
    /// The soundboard grid is open.
    @Published var isShowingSoundboard = false

    // Rooms
    /// Set while I'm in a room.
    @Published var call: CallState? {
        // Leaving or switching rooms ends my place at the table tennis.
        didSet {
            if oldValue?.room != call?.room || oldValue?.isConnecting != call?.isConnecting { games.peersChanged() }
            // Raised hands belong to one room: leaving or switching clears them all, mine too.
            if oldValue?.room != call?.room { clearHands() }
        }
    }
    /// When I last finished joining a room (for the teammate chimes).
    private var joinedAt = Date.distantPast
    /// Which room each teammate is in, from presence (known even when I'm in none).
    @Published var roomMembers: [UUID: Int] = [:]
    /// Teammates I'm calling, and the room I'm calling each of them to.
    @Published var ringingTeammates: [UUID: Int] = [:]
    /// Someone is calling me.
    @Published var incomingRing: IncomingRing?
    /// Lets the app delegate open the panel when someone rings me.
    var onRing: (() -> Void)?
    /// A short neutral message such as "Maya can't join right now."
    @Published var notice: String?
    @Published var doNotDisturb = false
    @Published var isMuted = false
    @Published var isSharingScreen = false
    /// Teammates whose screen I can currently watch.
    @Published var sharingTeammates: Set<UUID> = []
    /// Drawing on my own shared screen is switched on.
    @Published var isDrawingOnOwnScreen = false
    /// Who is audibly speaking in my room right now.
    @Published var speaking: Set<UUID> = []
    /// Raised hands in my room (mine included): when each went up, in seconds since 1970.
    @Published var hands: [UUID: Double] = [:]
    /// How long I've talked since raising my hand; past a couple of seconds it goes down.
    private var handTalkTime: TimeInterval = 0
    private var handTalkStarted: Date?
    private var handTalkCheck: Task<Void, Never>?
    private var isSelfSpeaking = false
    private var lastSelfSpoke = Date.distantPast

    /// What each teammate last said about themselves for the virtual office.
    private var officeInfo: [UUID: OfficeSignal] = [:]
    /// Someone has their office open until then; otherwise I keep quiet.
    private var officeWatchedUntil = Date.distantPast
    /// The team whose balls, scores and drawings the office holds.
    private var officeTeam: UUID?
    private var officeTask: Task<Void, Never>?
    private var officeTimer: Timer?
    private var officeSent: OfficeSignal?

    private let client: SupabaseClient?
    private var teamID: UUID?
    private var onlineIDs: Set<UUID> = []
    /// Every live connection each person has on the team channel (by its server
    /// reference), with the room it reports. Someone who reconnects briefly has two;
    /// when the old one times out they must stay online.
    private var connections: [UUID: [String: Int?]] = [:]
    private var presenceChannel: RealtimeChannelV2?
    private var presenceTask: Task<Void, Never>?
    private var signalTask: Task<Void, Never>?
    /// The call id of each call I'm making, by teammate.
    private var outgoingCalls: [UUID: String] = [:]
    /// My calls whose ring reached the other side.
    private var acknowledgedCalls: Set<String> = []
    /// Calls to me that are over (answered, declined, cancelled, missed): a late
    /// repeat of their ring must not ring again.
    private var endedCalls: Set<String> = []
    /// Waits to see whether the person calling me is really gone, not just reconnecting.
    private var callerGoneCheck: Task<Void, Never>?
    /// Notices network changes, after which the team channel may be quietly dead.
    private let pathMonitor = NWPathMonitor()
    private var networkKey: String?
    private var isReconnecting = false
    private let engine = CallEngine()
    /// Goes up each time I join or leave, so a slow join knows it's no longer wanted.
    private var joinAttempt = 0
    /// Set when this start follows an update I asked for.
    var afterUpdate: AfterUpdate?
    /// Coin flip and table tennis with the people in my room.
    let games = GameStore()

    init() {
        guard let config = AppConfig.load() else {
            client = nil
            phase = .needsConfig
            return
        }
        let client = makeSupabaseClient(config)
        self.client = client

        games.myID = { [weak self] in self?.me?.id }
        games.roomPeers = { [weak self] in self?.call?.connected ?? [] }
        games.isInRoom = { [weak self] in self?.call.map { !$0.isConnecting } ?? false }
        games.nameFor = { [weak self] id in
            guard let self else { return "Teammate" }
            if self.me?.id == id { return self.me?.name ?? "Me" }
            let name = self.teammates.first { $0.id == id }?.name ?? "Teammate"
            return name.components(separatedBy: " ").first ?? name
        }
        games.colorFor = { [weak self] id in
            guard let self else { return .pink }
            let person = self.me?.id == id ? self.me : self.teammates.first { $0.id == id }
            return person?.color ?? .pink
        }
        games.send = { [weak self] message, reliable in
            guard let data = try? JSONEncoder().encode(message) else { return }
            self?.engine.sendGame(data, reliable: reliable)
        }
        games.openWindow = { [weak self] in
            guard let self else { return }
            // Someone else flipped: show it without stealing focus from what I'm doing.
            OfficeWindow.shared.show(self.games.office, team: self, activate: false)
        }
        games.office.myID = { [weak self] in self?.me?.id }
        games.office.roster = { [weak self] in self?.officeRoster() ?? [] }
        games.office.join = { [weak self] in self?.joinRoom($0) }
        games.office.leave = { [weak self] in self?.leaveRoom() }
        games.office.send = { [weak self] in self?.sendOffice($0) }
        games.office.sayHi = { [weak self] in
            guard let self, let me = self.me else { return }
            self.sendOffice(OfficeSignal(kind: "hi", from: me.id, balls: self.games.office.balls.map(\.n),
                                         records: self.games.office.play.records.mapValues(\.n),
                                         boards: self.games.office.boardsKnown))
        }
        engine.onGame = { [weak self] data, user in self?.games.receive(data, from: user) }

        engine.onSoundboard = { id in
            if id == "stop" { return Soundboard.stop() }
            // Each person can silence these with Settings → Sounds.
            if Sounds.isEnabled { Soundboard.play(id) }
        }
        engine.onParticipantsChanged = { [weak self] ids in
            guard let self, let call = self.call else { return }
            // Chime when someone joins or leaves my room (not for the people
            // already there when I arrive).
            if !call.isConnecting, Date().timeIntervalSince(self.joinedAt) > 1.5 {
                if !ids.subtracting(call.connected).isEmpty {
                    Sounds.play(.teammateJoined)
                } else if !call.connected.subtracting(ids).isEmpty {
                    Sounds.play(.teammateLeft)
                }
            }
            // Someone new arrived: tell them my hand is up. Someone left: their hand goes.
            if let mine = self.me.flatMap({ self.hands[$0.id] }), !ids.subtracting(call.connected).isEmpty {
                self.sendHand(raised: true, at: mine)
            }
            for id in self.hands.keys where id != self.me?.id && !ids.contains(id) { self.hands[id] = nil }
            self.call?.connected = ids
            for id in ids { self.ringingTeammates[id] = nil }
            self.refreshOnline()
            self.games.peersChanged()
        }
        engine.onRemoteSharesChanged = { [weak self] ids in
            guard let self else { return }
            // Chime when a teammate in my room starts or stops sharing (not for a
            // share that was already on when I joined).
            if self.call != nil, Date().timeIntervalSince(self.joinedAt) > 1.5 {
                if !ids.subtracting(self.sharingTeammates).isEmpty {
                    Sounds.play(.teammateShareStarted)
                } else if !self.sharingTeammates.subtracting(ids).isEmpty {
                    Sounds.play(.teammateShareStopped)
                }
            }
            self.sharingTeammates = ids
        }
        engine.onLocalShareStopped = { [weak self] in
            if self?.isSharingScreen == true, self?.call != nil { Sounds.play(.shareStopped) }
            self?.isSharingScreen = false
            self?.isDrawingOnOwnScreen = false
        }
        engine.onDrawModeExited = { [weak self] in self?.isDrawingOnOwnScreen = false }
        engine.onSpeakersChanged = { [weak self] ids in self?.speaking = ids }
        engine.onHands = { [weak self] data, user in self?.receiveHand(data, from: user) }
        engine.onSelfSpeaking = { [weak self] on in self?.selfSpeakingChanged(on) }
        engine.colorForUser = { [weak self] id in
            guard let self else { return .systemPink }
            let person = self.me?.id == id ? self.me : self.teammates.first { $0.id == id }
            return NSColor(person?.color ?? .pink)
        }
        engine.nameForUser = { [weak self] id in
            guard let self else { return "Teammate" }
            if self.me?.id == id { return self.me?.name ?? "Me" }
            return self.teammates.first { $0.id == id }?.name ?? "Teammate"
        }

        engine.onSoundFailed = { [weak self] in
            self?.joinFailed("The call's sound stopped. Check your microphone and speakers in System Settings → Sound, then leave the room and join again.")
        }
        engine.onDisconnected = { [weak self] in
            guard let self, self.call != nil else { return }
            self.call = nil
            self.isMuted = false
            Sounds.play(.leave)
            self.notice = "You were disconnected from the room."
            Task { await self.updatePresence() }
        }

        watchConnection()

        Task { [weak self] in
            for await (event, session) in client.auth.authStateChanges {
                guard let self else { return }
                switch event {
                case .initialSession:
                    if session != nil {
                        await self.enterTeamIfMember()
                    } else {
                        self.phase = .welcome
                    }
                case .signedOut:
                    await self.resetToWelcome()
                default:
                    break
                }
            }
        }
    }

    // MARK: Joining

    /// Starts a new team with me as its first member.
    func startTeam(name: String) async {
        await onboard {
            try await $0.rpc("create_team", params: ["my_name": name]).execute()
        }
    }

    /// Joins an existing team using its code.
    func joinTeam(name: String, code: String) async {
        await onboard {
            try await $0.rpc("join_team", params: ["my_name": name, "team_code": code]).execute()
        }
    }

    private func onboard(_ action: (SupabaseClient) async throws -> Void) async {
        guard let client else { return }
        errorMessage = nil
        do {
            // Each Mac gets a silent anonymous account; there is nothing to sign in to.
            if client.auth.currentSession == nil {
                _ = try await client.auth.signInAnonymously()
            }
            try await action(client)
            await enterTeamIfMember()
        } catch {
            errorMessage = friendlyMessage(error)
        }
    }

    // MARK: Staying connected
    //
    // After sleep or a network change the team channel's connection can be dead
    // without the app knowing, so calls and presence stop arriving. Reconnect then.

    private func watchConnection() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.reconnectPresence() }
        }
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let key = path.status == .satisfied
                ? path.availableInterfaces.map(\.name).joined(separator: ",") : "offline"
            Task { @MainActor in self?.networkChanged(to: key) }
        }
        pathMonitor.start(queue: .main)
    }

    private func networkChanged(to key: String) {
        defer { networkKey = key }
        // The first report is the network as it is now, not a change.
        guard let previous = networkKey, previous != key, key != "offline" else { return }
        Task { await reconnectPresence() }
    }

    private func reconnectPresence() async {
        guard presenceChannel != nil, !isReconnecting, let client else { return }
        isReconnecting = true
        defer { isReconnecting = false }
        // Give the new network a moment to come up.
        try? await Task.sleep(for: .seconds(2))
        guard presenceChannel != nil else { return }
        await leavePresence()
        client.realtimeV2.disconnect()
        // The socket closes in the background; joining before it has would leave
        // the old connection delivering every message a second time.
        try? await Task.sleep(for: .seconds(1))
        await joinPresence()
        await updatePresence()
    }

    private func enterTeamIfMember() async {
        await reloadTeam()
        if phase == .inTeam {
            await joinPresence()
            returnAfterUpdate()
        }
    }

    // MARK: Updating in a call

    /// Notes the room I'm in and leaves the call, just before restarting for an update.
    func prepareForUpdate() async {
        AfterUpdate(room: call?.number, isMuted: call != nil && isMuted).save()
        guard call != nil else { return }
        joinAttempt += 1
        call = nil
        cancelAllCalls()
        // Not worth holding the update up for.
        var hasLeft = false
        Task { await engine.disconnect(); hasLeft = true }
        for _ in 0 ..< 20 where !hasLeft { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// Back into the room I was in when I clicked Update, still muted if I was.
    private func returnAfterUpdate() {
        guard let back = afterUpdate else { return }
        afterUpdate = nil
        guard call == nil, let room = back.room, Rooms.numbers.contains(room) else { return }
        isMuted = back.isMuted
        let said = notice
        joinRoom(room)
        notice = said
    }

    private func resetToWelcome() async {
        await leavePresence()
        me = nil
        teammates = []
        teamCode = nil
        teamID = nil
        leaveRoom()
        stopIncomingRing()
        phase = .welcome
    }

    // MARK: Team

    /// Loads my profile, my teammates and the team code, and sets the phase.
    /// Row-level security limits the rows to my own team.
    func reloadTeam() async {
        guard let client, let userID = client.auth.currentSession?.user.id else {
            phase = .welcome
            return
        }
        do {
            let profiles: [ProfileRow] = try await client.from("profiles").select().execute().value

            guard let mine = profiles.first(where: { $0.id == userID }), let team = mine.teamID else {
                // No profile yet, or I was removed from the team.
                if phase == .inTeam { await resetToWelcome() } else { phase = .welcome }
                return
            }
            let teams: [TeamRow] = try await client.from("teams").select("code").execute().value

            if let old = officeTeam, old != team { games.office.forgetShared() }
            officeTeam = team
            teamID = team
            teamCode = teams.first?.code
            me = Teammate(mine, isOnline: true)
            teammates = profiles
                .filter { $0.id != userID }
                .map { Teammate($0, isOnline: isLive($0.id)) }
            phase = .inTeam
        } catch {
            errorMessage = friendlyMessage(error)
            if phase == .loading { phase = .welcome }
        }
    }

    func rename(to name: String) async {
        await run { try await $0.rpc("set_my_name", params: ["new_name": name]).execute() }
    }

    // MARK: Profile photo

    /// Lets me pick a photo, shrinks it to a 256-pixel square and uploads it.
    func choosePhoto() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Profile Photo"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let image = NSImage(contentsOf: url), let jpeg = Self.avatarJPEG(from: image) else {
            errorMessage = "That file isn't a photo the app can read."
            return
        }
        Task { await uploadPhoto(jpeg) }
    }

    private func uploadPhoto(_ jpeg: Data) async {
        guard let client, let me else { return }
        let old = me.avatarPath
        let path = "\(me.id.uuidString.lowercased())/\(Int(Date().timeIntervalSince1970)).jpg"
        await run {
            try await $0.storage.from("avatars").upload(
                path, data: jpeg,
                options: FileOptions(cacheControl: "31536000", contentType: "image/jpeg", upsert: true)
            )
            try await $0.rpc("set_my_avatar", params: ["path": path]).execute()
        }
        if errorMessage == nil, let old { _ = try? await client.storage.from("avatars").remove(paths: [old]) }
    }

    func removePhoto() async {
        guard let client, let old = me?.avatarPath else { return }
        await run { try await $0.rpc("set_my_avatar", params: ["path": AnyJSON.null]).execute() }
        if errorMessage == nil { _ = try? await client.storage.from("avatars").remove(paths: [old]) }
    }

    /// The middle square of the image, 256x256, as a JPEG.
    static func avatarJPEG(from image: NSImage) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = min(cg.width, cg.height)
        let crop = CGRect(x: (cg.width - side) / 2, y: (cg.height - side) / 2, width: side, height: side)
        guard let square = cg.cropping(to: crop) else { return nil }
        let size = 256
        guard let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(square, in: CGRect(x: 0, y: 0, width: size, height: size))
        guard let output = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: output).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }

    func remove(_ teammate: Teammate) async {
        await run {
            try await $0.rpc("remove_from_team", params: ["member": teammate.id.uuidString]).execute()
        }
    }

    func leaveTeam() async {
        guard let id = me?.id else { return }
        await run { try await $0.rpc("remove_from_team", params: ["member": id.uuidString]).execute() }
    }

    /// Replaces the team code so the old one stops working.
    func regenerateCode() async {
        await run { try await $0.rpc("regenerate_team_code").execute() }
    }

    func copyTeamCode(announce: Bool = false) {
        guard let teamCode else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(teamCode, forType: .string)
        guard announce else { return }
        let message = "Team code copied. Send it to a teammate."
        notice = message
        Task {
            try? await Task.sleep(for: .seconds(3))
            if notice == message { notice = nil }
        }
    }

    private func run(_ action: (SupabaseClient) async throws -> Void) async {
        guard let client else { return }
        errorMessage = nil
        do {
            try await action(client)
            await reloadTeam()
        } catch {
            errorMessage = friendlyMessage(error)
        }
    }

    // MARK: Presence

    private func joinPresence() async {
        guard let client, let teamID, let userID = me?.id else { return }
        guard presenceChannel == nil else { return }

        let channel = client.realtimeV2.channel("team:\(teamID.uuidString.lowercased())") {
            $0.presence.key = userID.uuidString.lowercased()
        }
        presenceChannel = channel

        // Listen before subscribing so the first full sync is not missed.
        let changes = channel.presenceChange()
        presenceTask = Task { [weak self] in
            for await change in changes {
                await self?.applyPresence(change.rawMessage)
            }
        }

        let signals = channel.broadcastStream(event: "call")
        signalTask = Task { [weak self] in
            for await message in signals {
                guard let payload = message["payload"]?.objectValue,
                      let signal = try? payload.decode(as: CallSignal.self)
                else { continue }
                await self?.receive(signal)
            }
        }

        let office = channel.broadcastStream(event: "office")
        officeTask = Task { [weak self] in
            for await message in office {
                guard let payload = message["payload"]?.objectValue,
                      let signal = try? payload.decode(as: OfficeSignal.self)
                else { continue }
                self?.receiveOffice(signal)
            }
        }

        do {
            try await channel.subscribeWithError()
            try await channel.track(PresenceState(userID: userID.uuidString.lowercased(), room: nil))
        } catch {
            errorMessage = "Couldn't connect for live presence: \(friendlyMessage(error))"
        }
    }

    private func leavePresence() async {
        presenceTask?.cancel()
        presenceTask = nil
        signalTask?.cancel()
        signalTask = nil
        officeTask?.cancel()
        officeTask = nil
        officeInfo = [:]
        officeWatchedUntil = .distantPast
        if let channel = presenceChannel {
            await channel.untrack()
            await client?.realtimeV2.removeChannel(channel)
        }
        presenceChannel = nil
        onlineIDs = []
        connections = [:]
        roomMembers = [:]
    }

    /// Tells the team which room I'm in, so they see it without being in it.
    private func updatePresence() async {
        guard let channel = presenceChannel, let me else { return }
        let room = call?.isConnecting == false ? call?.number : nil
        try? await channel.track(PresenceState(userID: me.id.uuidString.lowercased(), room: room))
    }

    /// Reads the server's presence messages directly: the SDK's summary keeps only one
    /// connection per person, which marked people offline when a stale connection of
    /// theirs timed out while their current one was fine.
    private func applyPresence(_ message: RealtimeMessageV2) async {
        func entries(_ json: JSONObject?) -> [(id: UUID, ref: String, room: Int?)] {
            var found: [(UUID, String, Int?)] = []
            for value in (json ?? [:]).values {
                for meta in value.objectValue?["metas"]?.arrayValue ?? [] {
                    guard let meta = meta.objectValue,
                          let ref = meta["phx_ref"]?.stringValue,
                          let id = meta["user_id"]?.stringValue.flatMap(UUID.init(uuidString:))
                    else { continue }
                    let room = meta["room"]?.intValue ?? meta["room"]?.doubleValue.map { Int($0) }
                    found.append((id, ref, room))
                }
            }
            return found
        }

        let joined: [(id: UUID, ref: String, room: Int?)]
        if message.event == "presence_state" {
            // The full list, sent when (re)joining the channel.
            connections = [:]
            joined = entries(message.payload)
        } else {
            for entry in entries(message.payload["leaves"]?.objectValue) {
                connections[entry.id]?[entry.ref] = nil
                if connections[entry.id]?.isEmpty == true { connections[entry.id] = nil }
            }
            joined = entries(message.payload["joins"]?.objectValue)
        }
        for entry in joined {
            connections[entry.id, default: [:]][entry.ref] = .some(entry.room)
        }

        onlineIDs = Set(connections.keys)
        officeInfo = officeInfo.filter { onlineIDs.contains($0.key) }
        var rooms: [UUID: Int] = [:]
        for (id, refs) in connections {
            // If any of their connections says it is in a room, show them there.
            if let room = refs.sorted(by: { $0.key < $1.key }).compactMap({ $0.value }).last,
               Rooms.numbers.contains(room) {
                rooms[id] = room
            }
        }
        if let myID = me?.id { rooms[myID] = nil }
        roomMembers = rooms
        // Someone I'm calling arrived in the room I called them to.
        ringingTeammates = ringingTeammates.filter { roomMembers[$0.key] != $0.value }
        // Whoever is calling me went offline.
        // Only once they've been gone a few seconds: calling me moves them into a room,
        // which briefly swaps their connection and must not silence my ring.
        if let ring = incomingRing, !onlineIDs.contains(ring.from), callerGoneCheck == nil {
            callerGoneCheck = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled else { return }
                self.callerGoneCheck = nil
                if self.incomingRing == ring, !self.onlineIDs.contains(ring.from) {
                    self.stopIncomingRing()
                }
            }
        }

        // Someone we don't know yet came online: a new teammate just joined.
        let known = Set(teammates.map(\.id)).union([me?.id].compactMap { $0 })
        if !Set(joined.map(\.id)).isSubset(of: known) {
            await reloadTeam()
        }
        refreshOnline()
    }

    /// Online means on the team channel, or (whatever the channel says) right here in
    /// my room: someone talking to me is plainly online.
    private func isLive(_ id: UUID) -> Bool {
        onlineIDs.contains(id) || (call?.connected.contains(id) ?? false)
    }

    private func refreshOnline() {
        for index in teammates.indices {
            let live = isLive(teammates[index].id)
            if teammates[index].isOnline != live { teammates[index].isOnline = live }
        }
    }

    // MARK: Rooms
    //
    // Three always-open voice rooms, like voice channels. You join one, teammates see
    // where you are, and they drop in when they want. Ringing only gets attention.

    var sortedTeammates: [Teammate] {
        teammates.sorted {
            if $0.isOnline != $1.isOnline { return $0.isOnline }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    var isInRoom: Bool { call != nil }

    /// The room a teammate is in: heard directly when they're in mine, otherwise from presence.
    func room(of teammate: Teammate) -> Int? {
        if let call, !call.isConnecting, call.connected.contains(teammate.id) { return call.number }
        return roomMembers[teammate.id]
    }

    func isInMyRoom(_ teammate: Teammate) -> Bool {
        call != nil && room(of: teammate) == call?.number
    }

    /// Teammates in a room, not counting me.
    func teammates(in number: Int) -> [Teammate] {
        teammates.filter { room(of: $0) == number }
    }

    /// Joins a room, leaving the one I'm in first.
    func joinRoom(_ number: Int) {
        guard let teamID, Rooms.numbers.contains(number), call?.number != number else { return }
        let switching = call != nil
        if incomingRing != nil { stopIncomingRing() }
        notice = nil
        errorMessage = nil
        // Moving rooms ends any calls I was making to the old one.
        cancelAllCalls()
        isSharingScreen = false
        isDrawingOnOwnScreen = false
        let room = "\(teamID.uuidString.lowercased()):room\(number)"
        call = CallState(room: room, number: number)
        joinAttempt += 1
        let attempt = joinAttempt
        Task {
            if switching { await engine.disconnect() }
            guard await joinAudio(room: room, attempt: attempt) else { return }
            await updatePresence()
        }
    }

    /// Gets a pass from the server and connects the microphone. False if it failed
    /// or I left while connecting.
    private func joinAudio(room: String, attempt: Int) async -> Bool {
        guard let client else { return false }
        // Not the room's name: I may have left and come back to the same one.
        func isCurrent() -> Bool { attempt == joinAttempt && call != nil }
        guard await CallEngine.requestMicrophone() else {
            guard attempt == joinAttempt else { return false }
            call = nil
            joinFailed("Microphone access is off. Allow it in System Settings → Privacy & Security → Microphone.")
            return false
        }
        do {
            let pass: CallPass = try await client.functions.invoke(
                "livekit-token", options: .init(body: ["room": room])
            )
            guard isCurrent() else { return false }
            // Keep my mute setting when moving between rooms, or coming back after an update.
            let muted = isMuted
            try await engine.connect(url: pass.url, token: pass.token, muted: muted)
            if isCurrent(), isMuted != muted { _ = await engine.setMuted(isMuted) }
        } catch {
            // The engine closed its own connection; a newer join is none of my business.
            guard attempt == joinAttempt else { return false }
            let left = call == nil && error is CancellationError
            call = nil
            if !left { joinFailed("Couldn't join the room: \(friendlyMessage(error))") }
            return false
        }
        // Left or switched rooms while we were connecting.
        guard isCurrent() else { return false }
        call?.isConnecting = false
        joinedAt = Date()
        Sounds.play(.join)
        return true
    }

    /// Says why on the panel, and in the office, where I may have clicked the room.
    private func joinFailed(_ message: String) {
        errorMessage = message
        games.office.say(message, 10)
    }

    func leaveRoom() {
        guard call != nil else { return }
        joinAttempt += 1
        call = nil
        Sounds.play(.leave)
        cancelAllCalls()
        isMuted = false
        isSharingScreen = false
        isDrawingOnOwnScreen = false
        Task {
            await engine.disconnect()
            await updatePresence()
        }
    }

    // MARK: Calling a teammate to a room
    //
    // Pick a room from the bell menu: I go to that room and their Mac rings like a phone
    // until they accept, decline, I stop calling, or 30 seconds pass.

    /// Calls a teammate to a room, moving me there first if I'm elsewhere.
    ///
    /// The ring is repeated every few seconds until their app says it's ringing: a
    /// single message can be lost on a connection that went stale (after sleep or a
    /// network change) while I'd still be shown as calling. With no answer at all
    /// in 8 seconds I stop and say they couldn't be reached.
    func ring(_ teammate: Teammate, to number: Int) {
        guard teammate.isOnline, Rooms.numbers.contains(number), room(of: teammate) != number else { return }
        if call?.number != number { joinRoom(number) }
        let callID = UUID().uuidString
        ringingTeammates[teammate.id] = number
        outgoingCalls[teammate.id] = callID
        notice = nil
        Task {
            let started = Date()
            var lastSent = Date.distantPast
            while ringingTeammates[teammate.id] == number, outgoingCalls[teammate.id] == callID {
                let elapsed = Date().timeIntervalSince(started)
                let reached = acknowledgedCalls.contains(callID)
                if elapsed >= Self.unansweredAfter || (!reached && elapsed >= Self.unreachedAfter) {
                    ringingTeammates[teammate.id] = nil
                    endOutgoingCall(to: teammate.id, callID: callID)
                    await send(.cancel, to: teammate.id, roomNumber: number, callID: callID)
                    notice = reached
                        ? "\(teammate.name) didn't answer."
                        : "Couldn't reach \(teammate.name). They may be offline or asleep."
                    return
                }
                if !reached, Date().timeIntervalSince(lastSent) >= Self.ringRepeat {
                    lastSent = Date()
                    await send(.ring, to: teammate.id, roomNumber: number, callID: callID)
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
            endOutgoingCall(to: teammate.id, callID: callID)
        }
    }

    static let ringRepeat: TimeInterval = 3
    static let unreachedAfter: TimeInterval = 8
    static let unansweredAfter: TimeInterval = 30

    private func endOutgoingCall(to id: UUID, callID: String) {
        if outgoingCalls[id] == callID { outgoingCalls[id] = nil }
        acknowledgedCalls.remove(callID)
    }

    /// Stops calling a teammate; their phone stops ringing.
    func stopCalling(_ teammate: Teammate) {
        guard let number = ringingTeammates.removeValue(forKey: teammate.id) else { return }
        let callID = outgoingCalls.removeValue(forKey: teammate.id)
        Task { await send(.cancel, to: teammate.id, roomNumber: number, callID: callID) }
    }

    private func cancelAllCalls() {
        let calls = ringingTeammates
        let ids = outgoingCalls
        ringingTeammates = [:]
        outgoingCalls = [:]
        Task {
            for (id, number) in calls { await send(.cancel, to: id, roomNumber: number, callID: ids[id]) }
        }
    }

    /// Accept: join the room I'm being called to.
    func acceptRing() {
        guard let ring = incomingRing else { return }
        stopIncomingRing()
        joinRoom(ring.roomNumber)
    }

    /// Decline: the caller is told.
    func declineRing() {
        guard let ring = incomingRing else { return }
        stopIncomingRing()
        Task { await send(.decline, to: ring.from, roomNumber: ring.roomNumber, callID: ring.callID) }
    }

    private func stopIncomingRing() {
        if let id = incomingRing?.callID { endedCalls.insert(id) }
        incomingRing = nil
        callerGoneCheck?.cancel()
        callerGoneCheck = nil
        Ringtone.stop()
    }

    /// Opens the virtual office in its own window.
    func showOffice() {
        isShowingSoundboard = false
        OfficeWindow.shared.show(games.office, team: self)
    }

    /// Plays a soundboard clip here and, when I'm in a room, for everyone in it.
    func playSoundboard(_ id: String) {
        Soundboard.play(id)
        if call != nil { engine.sendSoundboard(id) }
    }

    /// Stops the soundboard clip here and, when I'm in a room, for everyone in it.
    func stopSoundboard() {
        Soundboard.stop()
        if call != nil { engine.sendSoundboard("stop") }
    }

    func toggleMute() {
        isMuted.toggle()
        let muted = isMuted
        Sounds.play(muted ? .muted : .unmuted)
        let attempt = joinAttempt
        Task {
            guard await !engine.setMuted(muted), attempt == joinAttempt, isMuted == muted else { return }
            isMuted = !muted
            joinFailed(muted ? "Couldn't mute the microphone. Leave the room to be sure." : "The microphone didn't start, so you're still muted. Check it in System Settings → Sound.")
        }
    }

    // MARK: Raise hand
    //
    // A queue for who wants to talk next. Each hand carries the time it went up, so
    // everyone in the room sees the same order.

    var isHandRaised: Bool { me.map { hands[$0.id] != nil } ?? false }

    /// Place in the queue (1 = next), or nil if their hand is down.
    func handPosition(of id: UUID) -> Int? {
        guard hands[id] != nil else { return nil }
        let order = hands.sorted { a, b in
            a.value != b.value ? a.value < b.value : a.key.uuidString.uppercased() < b.key.uuidString.uppercased()
        }
        return order.firstIndex { $0.key == id }.map { $0 + 1 }
    }

    func toggleHand() {
        guard let me, let call, !call.isConnecting else { return }
        if hands[me.id] != nil {
            lowerMyHand()
        } else {
            let at = Date().timeIntervalSince1970
            hands[me.id] = at
            handTalkTime = 0
            handTalkStarted = nil
            sendHand(raised: true, at: at)
            // Already mid-sentence: that counts toward lowering it.
            if isSelfSpeaking { selfSpeakingChanged(true) }
        }
    }

    private func lowerMyHand() {
        guard let me, hands[me.id] != nil else { return }
        hands[me.id] = nil
        handTalkCheck?.cancel()
        handTalkStarted = nil
        sendHand(raised: false, at: nil)
    }

    private func clearHands() {
        hands = [:]
        isSelfSpeaking = false
        handTalkCheck?.cancel()
        handTalkStarted = nil
    }

    private func sendHand(raised: Bool, at: Double?) {
        guard let data = try? JSONEncoder().encode(HandMessage(t: raised ? "raise" : "lower", at: at)) else { return }
        engine.sendHands(data)
    }

    func receiveHand(_ data: Data, from user: UUID) {
        guard call != nil, let message = try? JSONDecoder().decode(HandMessage.self, from: data) else { return }
        switch message.t {
        case "raise":
            let isNew = hands[user] == nil
            hands[user] = message.at ?? Date().timeIntervalSince1970
            // A repeat for someone who just joined isn't news to me.
            if isNew, Date().timeIntervalSince(joinedAt) > 1.5, Sounds.isEnabled { Sounds.play(.handRaised) }
        case "lower":
            hands[user] = nil
        default:
            break
        }
    }

    /// Talking for about 2½ seconds in total (not a cough or an "mm-hm") lowers my hand.
    func selfSpeakingChanged(_ on: Bool) {
        if on || isSelfSpeaking { lastSelfSpoke = Date() }
        isSelfSpeaking = on
        guard isHandRaised else { return }
        if on {
            guard handTalkStarted == nil else { return }
            handTalkStarted = Date()
            let left = max(0, 2.5 - handTalkTime)
            handTalkCheck?.cancel()
            handTalkCheck = Task { [weak self] in
                try? await Task.sleep(for: .seconds(left))
                guard !Task.isCancelled else { return }
                self?.lowerMyHand()
            }
        } else if let started = handTalkStarted {
            handTalkTime += Date().timeIntervalSince(started)
            handTalkStarted = nil
            handTalkCheck?.cancel()
        }
    }

    // MARK: Virtual office
    //
    // Presence says who's online and in which room. The rest (talking, muted, where
    // someone wandered to) is sent on the team channel, and only while somebody has
    // their office open: an open office says "hi" every 20 seconds.

    private func officeRoster() -> [OfficePerson] {
        var people: [OfficePerson] = []
        if let me {
            let mine = myOfficeSignal(me)
            people.append(OfficePerson(id: me.id, name: me.name, shirt: Self.shirts[me.colorIndex % Self.shirts.count], room: call?.number ?? 0,
                                       talking: mine.talking == true, muted: mine.muted == true, dnd: doNotDisturb,
                                       hand: mine.hand == true, sharing: isSharingScreen))
        }
        for t in teammates where t.isOnline {
            let info = officeInfo[t.id], room = room(of: t) ?? 0, withMe = isInMyRoom(t)
            people.append(OfficePerson(
                id: t.id, name: t.name.components(separatedBy: " ").first ?? t.name,
                shirt: Self.shirts[t.colorIndex % Self.shirts.count], room: room,
                // In my own room the call itself knows best.
                talking: room > 0 && (withMe ? speaking.contains(t.id) : info?.talking == true),
                muted: room > 0 && info?.muted == true, dnd: info?.dnd == true,
                hand: room > 0 && (withMe ? hands[t.id] != nil : info?.hand == true),
                sharing: room > 0 && (withMe ? sharingTeammates.contains(t.id) : info?.sharing == true),
                target: info?.target, drink: info?.drink, lie: info?.lie == true, react: info?.react, reactN: info?.reactN ?? 0,
                act: info?.act, item: info?.item.flatMap { $0.count < 12 ? $0 : nil }, itemN: info?.itemN ?? 0, wear: info?.wear
            ))
        }
        return people
    }

    /// Shirt colours matching `Teammate.palette`.
    private static let shirts = [0xff5c8a, 0xff9f43, 0x4cc26a, 0x3fb8c4, 0x4d8dff, 0xa46bf5, 0xf7d046, 0xf2545b]

    private func myOfficeSignal(_ me: Teammate) -> OfficeSignal {
        let spot = games.office.myTarget
        // Held a moment, so gaps between words don't flicker.
        let talking = call != nil && !isMuted && (isSelfSpeaking || Date().timeIntervalSince(lastSelfSpoke) < 0.6)
        return OfficeSignal(kind: "me", from: me.id, x: spot.map { ($0.x * 10).rounded() / 10 }, y: spot.map { ($0.y * 10).rounded() / 10 },
                            talking: talking, muted: call != nil && isMuted, dnd: doNotDisturb, hand: isHandRaised, sharing: isSharingScreen,
                            drink: games.office.myDrink, lie: games.office.myLie ? true : nil,
                            react: games.office.myReaction, reactN: games.office.myReaction == nil ? nil : games.office.reactionCount,
                            act: games.office.doing?.act.rawValue, item: games.office.doing?.item, itemN: games.office.doing?.itemN, wear: games.office.myWear)
    }

    func receiveOffice(_ signal: OfficeSignal) {
        guard let me, signal.from != me.id else { return }
        if signal.kind == "me" {
            officeInfo[signal.from] = signal
        } else if signal.kind == "hi" {
            games.office.missed(signal) { id in teammates.contains { $0.id == id && $0.isOnline } }.forEach(sendOffice)
            officeWatchedUntil = Date().addingTimeInterval(45)
            officeSent = nil
            guard officeTimer == nil else { return }
            // While someone watches: say so when anything about me changes, 8 times a second at most.
            let timer = Timer(timeInterval: 1.0 / 8, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.officeTick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            officeTimer = timer
        } else {
            games.office.receive(signal)
        }
    }

    private func officeTick() {
        guard Date() < officeWatchedUntil, let me else {
            officeTimer?.invalidate()
            officeTimer = nil
            return
        }
        let now = myOfficeSignal(me)
        guard now != officeSent else { return }
        officeSent = now
        sendOffice(now)
    }

    private func sendOffice(_ signal: OfficeSignal) {
        guard let channel = presenceChannel else { return }
        Task { try? await channel.broadcast(event: "office", message: signal) }
    }

    // MARK: Screen sharing

    var hasScreenRecordingPermission: Bool { CallEngine.hasScreenRecordingPermission }

    func requestScreenRecordingPermission() {
        CallEngine.requestScreenRecordingPermission()
    }

    /// Quits and reopens the app. macOS only applies a newly granted Screen Recording
    /// permission at launch, so this saves a trip to the gear menu and Finder.
    func restartApp() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = Array(CommandLine.arguments.dropFirst())
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApplication.shared.terminate(nil) }
        }
    }

    func shareSources() async -> [ShareSource] {
        await engine.shareSources()
    }

    func startSharing(_ source: ShareSource) {
        guard call != nil else { return }
        errorMessage = nil
        Task {
            do {
                try await engine.startSharing(source)
                isSharingScreen = true
                Sounds.play(.shareStarted)
            } catch {
                isSharingScreen = false
                errorMessage = "Couldn't share the screen: \(friendlyMessage(error))"
            }
        }
    }

    func stopSharing() {
        Task { await engine.stopSharing() }
    }

    /// Lets me draw on my own shared screen; Esc or the same button switches it off.
    func toggleDrawMode() {
        guard isSharingScreen else { return }
        isDrawingOnOwnScreen.toggle()
        engine.setDrawMode(isDrawingOnOwnScreen)
    }

    /// Clears everyone's drawings on my shared screen.
    func clearDrawings() {
        engine.clearMyBoard()
    }

    /// Reopens a teammate's shared screen if its window was closed.
    func showSharedScreen(of teammate: Teammate) {
        engine.showViewer(for: teammate.id)
    }

    // MARK: Signals

    private func receive(_ signal: CallSignal) async {
        guard signal.to == me?.id else { return }
        let name = teammates.first { $0.id == signal.from }?.name ?? signal.name

        switch signal.kind {
        case .ring:
            guard let number = signal.roomNumber, Rooms.numbers.contains(number) else { return }
            // Already in the room they're calling me to.
            if call?.number == number { return }
            // A late repeat of a call that's already over.
            if let id = signal.callID, endedCalls.contains(id) { return }
            if doNotDisturb {
                await send(.busy, to: signal.from, roomNumber: number, callID: signal.callID)
                return
            }
            // A repeat of the call that's ringing now: just say it's ringing.
            if let ring = incomingRing, ring.from == signal.from, ring.roomNumber == number,
               ring.callID == signal.callID {
                await send(.ringing, to: signal.from, roomNumber: number, callID: signal.callID)
                return
            }
            if let current = incomingRing?.callID { endedCalls.insert(current) }
            callerGoneCheck?.cancel()
            callerGoneCheck = nil
            let ring = IncomingRing(from: signal.from, fromName: name, roomNumber: number, callID: signal.callID)
            incomingRing = ring
            Ringtone.start()
            onRing?()
            await send(.ringing, to: signal.from, roomNumber: number, callID: signal.callID)
            // Stop by itself if the caller's cancel never arrives.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(40))
                guard let self, self.incomingRing == ring else { return }
                self.stopIncomingRing()
                self.notice = "Missed call from \(name)."
            }

        case .cancel:
            if let id = signal.callID { endedCalls.insert(id) }
            guard let ring = incomingRing, ring.from == signal.from,
                  signal.callID == nil || ring.callID == nil || ring.callID == signal.callID
            else { return }
            stopIncomingRing()
            notice = "Missed call from \(name)."

        case .ringing:
            guard let id = signal.callID, outgoingCalls[signal.from] == id else { return }
            acknowledgedCalls.insert(id)

        case .decline, .busy:
            guard ringingTeammates[signal.from] != nil else { return }
            if let id = signal.callID, let mine = outgoingCalls[signal.from], id != mine { return }
            ringingTeammates[signal.from] = nil
            outgoingCalls[signal.from] = nil
            notice = signal.kind == .busy ? "\(name) is on Do Not Disturb." : "\(name) declined."
        }
    }

    private func send(_ kind: CallSignal.Kind, to id: UUID, roomNumber: Int?, callID: String? = nil) async {
        guard let me, let channel = presenceChannel else { return }
        let signal = CallSignal(kind: kind, from: me.id, to: id, room: "", name: me.name,
                                roomNumber: roomNumber, callID: callID)
        try? await channel.broadcast(event: "call", message: signal)
    }
}

extension Teammate {
    init(_ row: ProfileRow, isOnline: Bool) {
        self.init(
            id: row.id,
            name: row.name.isEmpty ? "Teammate" : row.name,
            isOnline: isOnline,
            colorIndex: row.colorIndex,
            avatarPath: row.avatarPath
        )
    }
}

#if DEBUG
extension TeamStore {
    /// For RingSelfTest: the team channel's name.
    var debugTeamTopic: String? { teamID.map { "team:\($0.uuidString.lowercased())" } }
    /// For RingSelfTest: what a wake from sleep does.
    func debugReconnect() async { await reconnectPresence() }
}
#endif
