import SwiftUI
#if DEBUG
import ScreenCaptureKit
#endif
import Combine

// A plain AppKit entry point. A SwiftUI `App` would need a scene, and the only
// windowless one (Settings) opens an empty Settings window on Cmd+comma.
@main
enum Main {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.mainMenu = makeMainMenu()
        app.run()
    }

    /// The menu bar is never visible (the app has no Dock icon), but text fields
    /// rely on these items for Cmd+C / Cmd+V / Cmd+A and friends.
    @MainActor
    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        return main
    }
}

/// Owns the menu bar icon and the popover (with its arrow) that drops from it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let team = TeamStore()
    private let updater = Updater()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var outsideClickMonitor: Any?
    /// The panel, shown in the popover (menu bar style) or the window (window style).
    private var host: NSHostingController<AnyView>!
    /// The normal window used in window style.
    private var window: NSWindow?
    private var style = AppStyle.current

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        ColorSelfTest.runIfAsked()
        #endif
        // Always dark: menus, popover and windows ignore the Mac's light mode.
        NSApp.appearance = NSAppearance(named: .darkAqua)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)
        updateIcon()

        host = NSHostingController(rootView: AnyView(TeamPanel().environmentObject(team).environmentObject(updater)))
        // Let the popover (or window) grow and shrink with the panel's content.
        host.sizingOptions = .preferredContentSize
        popover.behavior = .transient
        popover.delegate = self
        popover.animates = true
        // No arrow: just the rounded panel under the menu bar. (macOS has no public
        // switch for this; the key is checked so a future macOS without it is harmless.)
        if popover.responds(to: NSSelectorFromString("setShouldHideAnchor:")) {
            popover.setValue(true, forKey: "shouldHideAnchor")
        }
        applyStyle(showWindow: true)

        // Switch style as soon as it changes in Settings.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, AppStyle.current != self.style else { return }
                self.style = AppStyle.current
                self.applyStyle(showWindow: true)
            }
        }

        // Being rung opens the panel so the ring is right there.
        team.onRing = { [weak self] in self?.showForRing() }

        updater.onMessage = { [weak self] message in self?.team.notice = message }
        updater.isIdle = { [weak self] in
            guard let team = self?.team else { return false }
            return team.call == nil && team.incomingRing == nil && !team.isSharingScreen
        }
        updater.start()
        #if DEBUG
        runStyleSelfTestIfAsked()
        runGamesSelfTestIfAsked()
        runHandsSelfTestIfAsked()
        runOfficeSelfTestIfAsked()
        #endif
        #if DEBUG
        RingSelfTest.runIfAsked(team: team)
        #endif
    }

    /// The menu bar always shows the app's mark, whatever the app is doing.
    private func updateIcon() {
        guard let button = statusItem.button else { return }
        // Drawn as text so it follows the menu bar's light/dark colour.
        button.image = nil
        button.font = NSFont.systemFont(ofSize: 14)
        button.title = "✦✦"
        button.setAccessibilityLabel(AppInfo.name)
    }

    // MARK: App style

    /// Menu bar style: a popover under the menu bar icon, no Dock icon.
    /// Window style: a normal window and a Dock icon; the menu bar icon stays too.
    private func applyStyle(showWindow: Bool) {
        switch style {
        case .menuBar:
            window?.contentViewController = nil
            window?.orderOut(nil)
            popover.contentViewController = host
            NSApp.setActivationPolicy(.accessory)
        case .window:
            if popover.isShown { popover.performClose(nil) }
            popover.contentViewController = nil
            NSApp.setActivationPolicy(.regular)
            let window = self.window ?? makeWindow()
            window.contentViewController = host
            if showWindow { self.showWindow() }
        }
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = AppInfo.name
        // The panel already shows the name; keep the title bar clean.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setFrameAutosaveName("MainWindow")
        if !window.setFrameUsingName("MainWindow") { window.center() }
        self.window = window
        return window
    }

    private func showWindow() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        refreshTeam()
    }

    /// Someone is calling me: bring the panel up so the ring is right there.
    private func showForRing() {
        switch style {
        case .menuBar:
            showPopover()
        case .window:
            // Front without stealing focus; the Dock icon bounces until I come to the app.
            window?.orderFrontRegardless()
            NSApp.requestUserAttention(.criticalRequest)
        }
    }

    /// Clicking the Dock icon brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if style == .window { showWindow() }
        return true
    }

    private func refreshTeam() {
        // Refresh the list each time the panel opens (new or removed teammates).
        if team.phase == .inTeam {
            Task { await team.reloadTeam() }
        }
    }

    @objc private func togglePopover() {
        if style == .window { return showWindow() }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard style == .menuBar, let button = statusItem.button, !popover.isShown else { return }
        // Activate first so text fields in the popover can take keyboard focus.
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        // Paint the popover's own frame (and its arrow) black to match the panel.
        if let frame = popover.contentViewController?.view.window?.contentView?.superview {
            frame.wantsLayer = true
            frame.layer?.backgroundColor = NSColor.black.cgColor
        }
        watchForOutsideClicks()
        refreshTeam()
    }

    /// `.transient` alone misses clicks in other apps when ours isn't the active app,
    /// so also watch for clicks anywhere outside our own windows.
    private func watchForOutsideClicks() {
        guard outsideClickMonitor == nil else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in self?.popover.performClose(nil) }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        if popover.isShown { popover.performClose(nil) }
    }
}

#if DEBUG
extension AppDelegate {
    /// `--style-selftest`: switches style from inside the app (as Settings does),
    /// closes and reopens the window, switches back, prints the results and quits.
    @MainActor func runStyleSelfTestIfAsked() {
        guard CommandLine.arguments.contains("--style-selftest") else { return }
        Task { @MainActor in
            @MainActor func state(_ label: String) {
                let visible = window?.isVisible == true
                let policy = NSApp.activationPolicy() == .regular ? "dock" : "no-dock"
                print("STYLE-SELFTEST \(label): window=\(visible ? "shown" : "hidden") \(policy) popoverHasPanel=\(popover.contentViewController != nil)")
            }
            try? await Task.sleep(for: .seconds(2))
            state("start (menu bar)")
            UserDefaults.standard.set(AppStyle.window.rawValue, forKey: AppStyle.key)
            try? await Task.sleep(for: .seconds(1))
            state("switched to window")
            window?.performClose(nil)
            try? await Task.sleep(for: .seconds(1))
            state("after red close button")
            _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
            try? await Task.sleep(for: .seconds(1))
            state("after Dock click")
            showForRing()
            try? await Task.sleep(for: .seconds(1))
            state("after incoming call")
            UserDefaults.standard.set(AppStyle.menuBar.rawValue, forKey: AppStyle.key)
            try? await Task.sleep(for: .seconds(1))
            state("switched back to menu bar")
            exit(0)
        }
    }
}
#endif

#if DEBUG
extension AppDelegate {
    /// `--games-selftest <folder>`: opens the panel and the Games window, flips the coin,
    /// plays ping pong against a pretend opponent, saves pictures and quits.
    /// Fakes a room with two teammates, raises hands in order, snaps the panel, then
    /// checks that talking for a moment lowers my hand and a short "mm-hm" doesn't.
    @MainActor func runHandsSelfTestIfAsked() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--hands-selftest"), i + 1 < args.count else { return }
        let folder = URL(fileURLWithPath: args[i + 1])
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            let others = Array(team.teammates.prefix(2)).map(\.id)
            team.call = CallState(room: "selftest", number: 1, connected: Set(others), isConnecting: false)
            let now = Date().timeIntervalSince1970
            let raise = { (at: Double) in try! JSONEncoder().encode(HandMessage(t: "raise", at: at)) }
            if let a = others.first { team.receiveHand(raise(now - 20), from: a) }
            team.toggleHand()
            if others.count > 1 { team.receiveHand(raise(now - 5), from: others[1]) }
            let me = team.me!.id
            print("HANDS-SELFTEST order: me=\(team.handPosition(of: me) ?? 0) others=\(others.map { team.handPosition(of: $0) ?? 0 })")
            showPopover()
            try? await Task.sleep(for: .seconds(1.5))
            await snap(popover.contentViewController?.view.window, to: folder.appendingPathComponent("hands.png"))
            team.selfSpeakingChanged(true)
            try? await Task.sleep(for: .seconds(1))
            team.selfSpeakingChanged(false)
            try? await Task.sleep(for: .seconds(0.5))
            print("HANDS-SELFTEST after 1 s of talk: raised=\(team.isHandRaised)")
            team.selfSpeakingChanged(true)
            try? await Task.sleep(for: .seconds(1.8))
            print("HANDS-SELFTEST after 2.8 s of talk: raised=\(team.isHandRaised) me=\(team.handPosition(of: me).map(String.init) ?? "down")")
            team.selfSpeakingChanged(false)
            if let a = others.first { team.receiveHand(try! JSONEncoder().encode(HandMessage(t: "lower", at: nil)), from: a) }
            print("HANDS-SELFTEST after first lowers: others=\(others.map { team.handPosition(of: $0) ?? 0 })")
            try? await Task.sleep(for: .seconds(0.5))
            await snap(popover.contentViewController?.view.window, to: folder.appendingPathComponent("hands-after.png"))
            team.call = nil
            print("HANDS-SELFTEST after leaving: hands=\(team.hands.count)")
            exit(0)
        }
    }

    @MainActor func runGamesSelfTestIfAsked() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--games-selftest"), i + 1 < args.count else { return }
        let folder = URL(fileURLWithPath: args[i + 1])
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            showPopover()
            try? await Task.sleep(for: .seconds(1.5))
            await snap(popover.contentViewController?.view.window, to: folder.appendingPathComponent("panel.png"))
            team.isShowingSoundboard = true
            try? await Task.sleep(for: .seconds(0.8))
            await snap(popover.contentViewController?.view.window, to: folder.appendingPathComponent("soundboard.png"))
            team.isShowingSoundboard = false
            popover.performClose(nil)

            let games = team.games
            let me = team.me?.id ?? UUID()
            let bot = UUID()
            games.myID = { me }
            games.isInRoom = { true }
            games.roomPeers = { [bot] }
            games.send = { _, _ in }
            games.nameFor = { $0 == bot ? "Akshat" : "Prady" }
            games.colorFor = { $0 == bot ? .blue : .pink }
            team.showGames()
            try? await Task.sleep(for: .seconds(0.5))
            for round in 1 ... 2 {
                games.flipCoin()
                let start = Date()
                for (label, at) in [("rising", 0.2), ("top", 0.6), ("falling", 1.05), ("bounce", 1.4), ("settled", 2.5)] {
                    try? await Task.sleep(for: .seconds(max(0, at - Date().timeIntervalSince(start))))
                    await snap(GamesWindow.shared.nsWindow, to: folder.appendingPathComponent("coin\(round)-\(label).png"))
                }
                print("GAMES-SELFTEST coin \(round): \(games.coinHeads ? "heads" : "tails")")
            }
            var mismatches = 0
            for _ in 0 ..< 200 {
                let heads = Bool.random()
                let a = CoinToss(heads: heads).frame(at: CoinToss.duration).angle.truncatingRemainder(dividingBy: 360)
                if (a > 90 && a < 270) == heads { mismatches += 1 }
            }
            print("GAMES-SELFTEST coin faces: \(mismatches) mismatches in 200")

            games.tab = .pong
            games.play()
            print("GAMES-SELFTEST seat: left=\(games.left == me) right=\(games.right == nil ? "empty" : "taken")")
            games.debugAddBot(bot)
            // Move my paddle toward the ball, like a person would.
            let follow = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
                MainActor.assumeIsolated { games.pointer(at: games.ball.y + 0.03) }
            }
            RunLoop.main.add(follow, forMode: .common)
            try? await Task.sleep(for: .seconds(5))
            await snap(GamesWindow.shared.nsWindow, to: folder.appendingPathComponent("pong.png"))
            print("GAMES-SELFTEST after 5 s: phase=\(games.phase.rawValue) score=\(games.scoreL):\(games.scoreR) ball=\(String(format: "%.2f,%.2f", games.ball.x, games.ball.y))")
            try? await Task.sleep(for: .seconds(15))
            print("GAMES-SELFTEST after 20 s: phase=\(games.phase.rawValue) score=\(games.scoreL):\(games.scoreR)")
            games.receive(try! JSONEncoder().encode(GameMessage(t: .leave)), from: bot)
            print("GAMES-SELFTEST opponent left: phase=\(games.phase.rawValue) winner=\(games.winner == me ? "me" : "other")")
            await snap(GamesWindow.shared.nsWindow, to: folder.appendingPathComponent("pong-over.png"))

            // Tennis against each computer level, with a pretend me who runs to the
            // ball, swings and sometimes lobs.
            let tennis = games.tennis
            games.tab = .tennis
            games.isInRoom = { false }
            let player = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in
                MainActor.assumeIsolated {
                    let b = tennis.ball
                    tennis.pointer(at: CourtPoint(x: b.x - 0.06, y: min(b.y, -0.1), z: 0))
                    let near = hypot(b.x - (tennis.posA.x + 0.06), b.y - tennis.posA.y) < 0.13
                    if near || (tennis.phase == .serving && tennis.server == me && Int.random(in: 0 ..< 50) == 0) {
                        tennis.swing(lob: Int.random(in: 0 ..< 5) == 0)
                    }
                }
            }
            RunLoop.main.add(player, forMode: .common)
            for level in ComputerLevel.allCases {
                if tennis.isPlayer { tennis.leaveTable() }
                tennis.playComputer(level)
                try? await Task.sleep(for: .seconds(level == .medium ? 4 : 20))
                if level == .medium {
                    await snap(GamesWindow.shared.nsWindow, to: folder.appendingPathComponent("tennis.png"))
                    try? await Task.sleep(for: .seconds(16))
                }
                print("GAMES-SELFTEST tennis vs \(level.rawValue) after 20 s: phase=\(tennis.phase.rawValue) me \(tennis.scoreA) : \(tennis.scoreB) computer")
            }
            await snap(GamesWindow.shared.nsWindow, to: folder.appendingPathComponent("tennis-later.png"))
            // Two people: I'm on side B, so my court is drawn turned round.
            if tennis.isPlayer { tennis.leaveTable() }
            tennis.a = bot
            tennis.b = me
            tennis.phase = .playing
            print("GAMES-SELFTEST tennis as side B: viewFromB=\(tennis.viewFromB)")
            if let image = PixelTennis.render(tennis, now: Date()) {
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                    .write(to: folder.appendingPathComponent("tennis-side-b.png"))
                print("GAMES-SELFTEST tennis side B drew without crashing")
            }
            exit(0)
        }
    }

    /// Fills the office with pretend teammates (nothing is sent to the real team), checks
    /// seats, paths, doors and clicks, and saves pictures.
    @MainActor func runOfficeSelfTestIfAsked() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--office-selftest"), i + 1 < args.count else { return }
        let folder = URL(fileURLWithPath: args[i + 1])
        let demo = args.contains("--stay")
        Task { @MainActor in
            func check(_ what: String, _ ok: Bool) { print("OFFICE-SELFTEST \(ok ? "ok  " : "FAIL") \(what)") }
            func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "%08X-1111-4111-8111-%012X", n &* 0x9E3779, n))! }
            let office = team.games.office
            var people = ["Me", "Akshat", "Shazz", "Aakriti", "Yamla", "Anshika", "Ajeeb", "Noor", "Dev"].enumerated().map { n, name in
                OfficePerson(id: id(n + 1), name: name, shirt: [0xff5c8a, 0x4d8dff, 0xff9f43, 0xa46bf5, 0xf7d046, 0x4cc26a, 0xf2545b, 0x3fb8c4, 0x4cc26a][n],
                             room: [1, 1, 1, 1, 2, 2, 0, 0, 0][n])
            }
            people[1].talking = true; people[2].hand = true; people[3].muted = true; people[4].sharing = true; people[6].dnd = true
            var joins: [Int] = []
            office.myID = { id(1) }
            office.roster = { people }
            office.sayHi = {}
            office.savesStyle = false
            office.play.petStays = CGPoint(x: 480, y: 346)
            office.style = .office
            office.join = { joins.append($0); people[0].room = $0 }
            office.leave = { joins.append(0); people[0].room = 0 }

            // Every seat and standing spot can be reached from the lounge without crossing furniture.
            var bad = 0
            for room in 0 ... 3 {
                for spot in OfficePlan.spots(room) {
                    var at = CGPoint(x: 280, y: 316)
                    let way = OfficePlan.path(from: at, to: spot.point)
                    for (n, p) in way.enumerated() {
                        let last = n == way.count - 1
                        if !(last ? hypot(p.x - at.x, p.y - at.y) < 24 || OfficePlan.clearLine(at, p) : OfficePlan.clearLine(at, p)) { bad += 1 }
                        at = p
                    }
                    if at != spot.point { bad += 1 }
                }
            }
            check("paths to every spot (\(bad) bad)", bad == 0)
            let placed = OfficeStore.places(people), shuffled = OfficeStore.places(people.shuffled())
            check("same seating whatever the order", people.allSatisfy { placed[$0.id]?.point == shuffled[$0.id]?.point })
            check("no shared seats", Set(placed.values.map { "\($0.point)" }).count == people.count)

            // For comparing with the Windows app: seats, looks and walkable floor.
            for p in people {
                let look = OfficeLook(id: p.id, shirt: 0), at = placed[p.id]!.point
                print("OFFICE-PARITY \(p.id.uuidString) \(p.room) \(Int(at.x)),\(Int(at.y)) \(look.hair) \(look.hairColour) \(look.skin)")
            }
            print("OFFICE-PARITY floor " + OfficePlan.open.map { $0 ? "1" : "0" }.joined())
            team.showOffice()
            try? await Task.sleep(for: .seconds(1.2))
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("office.png"))
            office.stop() // from here the test moves time itself

            var now = Date()
            @MainActor func run(_ seconds: Double) { for _ in 0 ..< Int(seconds * 30) { now += 1.0 / 30; office.step(now: now) } }
            office.step(now: now)
            // Someone changes rooms: they walk, and arrive at a chair there.
            people[1].room = 3
            run(1)
            check("walking, not jumping", office.walkers[id(2)]?.isWalking == true)
            run(9)
            check("arrived in room 3", office.walkers[id(2)].map { OfficePlan.room(at: $0.position) == 3 && $0.isSeated } == true)

            // Me: out of my chair with the keys, through the door, into the lounge.
            office.click(CGPoint(x: 95, y: 215)); run(5)
            check("click on the floor walks there", office.walkers[id(1)].map { hypot($0.position.x - 95, $0.position.y - 215) < 3 } == true && joins.isEmpty)
            office.key(.down, down: true); run(1.2); office.key(.down, down: false); run(0.5)
            check("walking out of the door leaves the room", joins == [0] && people[0].room == 0)
            office.key(.up, down: true); run(1.2); office.key(.up, down: false); run(0.5)
            check("walking back in joins it", joins == [0, 1])
            office.key(.left, down: true); run(4); office.key(.left, down: false)
            check("walls stop me", office.walkers[id(1)].map { OfficePlan.isOpen($0.position) && $0.position.x > 5 } == true && joins == [0, 1])
            office.click(CGPoint(x: 280, y: 90)); run(8)
            check("clicking room 2 joins it once", joins == [0, 1, 2] && office.walkers[id(1)].map { OfficePlan.room(at: $0.position) == 2 } == true)
            // Joining from the main panel instead: my old spot is forgotten.
            people[0].room = 3; run(9)
            check("moved by the panel: I walk to a chair in room 3", office.walkers[id(1)].map { OfficePlan.room(at: $0.position) == 3 && $0.isSeated } == true && office.myTarget == nil)

            // A teammate's shared spot, sent as the app sends it; and nonsense is ignored.
            let sent = try! JSONEncoder().encode(OfficeSignal(kind: "me", from: id(5), x: 280, y: 215, talking: true))
            people[4].target = try! JSONDecoder().decode(OfficeSignal.self, from: sent).target
            run(6)
            check("teammate walks to the spot they sent", office.walkers[id(5)].map { hypot($0.position.x - 280, $0.position.y - 215) < 2 } == true)
            check("off-map spot ignored", OfficeSignal(kind: "me", from: id(5), x: 9999, y: -4).target == nil)
            people[4].target = CGPoint(x: 280, y: 20); run(6)
            check("spot inside a wall ignored", office.walkers[id(5)]?.isSeated == true)
            people += (20 ..< 34).map { OfficePerson(id: id($0), name: "P\($0)", shirt: 0x4d8dff, room: 2) }
            run(12)
            check("a crowded room still works", people.allSatisfy { office.walkers[$0.id] != nil })
            people.removeLast(14)

            let began = Date()
            for n in 0 ..< 60 { _ = office.picture(now: now + Double(n) / 30) }
            print(String(format: "OFFICE-SELFTEST one picture takes %.1f ms", Date().timeIntervalSince(began) / 60 * 1000))

            // Things to do. A second office stands in for a teammate's screen, on the same clock.
            OfficeSounds.isOn = false
            now = max(now, Date()) + 1
            func fun(_ what: String, _ ok: Bool) { check("fun: " + what, ok) }
            let mate = OfficeStore()
            mate.savesStyle = false
            mate.play.petStays = office.play.petStays
            mate.myID = { id(2) }
            var mine = 0, theirs = 0
            @MainActor func seen(_ from: OfficeStore, _ me: UUID) -> [OfficePerson] {
                people.map { p in
                    var p = p
                    if p.id == me { p.target = from.myTarget; p.lie = from.myLie; p.drink = from.myDrink; p.react = from.myReaction; p.reactN = from.reactionCount }
                    return p
                }
            }
            func wire(_ s: OfficeSignal) -> OfficeSignal { try! JSONDecoder().decode(OfficeSignal.self, from: JSONEncoder().encode(s)) }
            office.roster = { seen(mate, id(2)) }
            mate.roster = { seen(office, id(1)) }
            office.send = { mine += 1; mate.receive(wire($0)) }
            mate.send = { theirs += 1; office.receive(wire($0)) }
            @MainActor func both(_ seconds: Double) { for _ in 0 ..< Int(seconds * 30) { now += 1.0 / 30; office.step(now: now); mate.step(now: now) } }
            for i in people.indices { people[i].target = nil }
            people[0].room = 1; people[1].room = 1
            both(9)
            joins = []
            let l1 = Double(OfficePlan.left(1)), l2 = Double(OfficePlan.left(2))
            fun("the balls lie on open floor", (0 ... 3).allSatisfy { OfficePlan.isOpen(OfficePlan.ballHome($0)) && OfficePlan.room(at: OfficePlan.ballHome($0)) == $0 })
            fun("drinks can be reached", (0 ... 3).allSatisfy { z in OfficePlan.drinkSpots(z).allSatisfy { OfficePlan.isOpen($0) && OfficePlan.room(at: $0) == z } })
            office.click(CGPoint(x: l2 + 37, y: 225)); both(1)
            fun("the water in a room I'm not in does nothing", joins.isEmpty && people[0].room == 1 && office.myDrink == nil)
            office.click(CGPoint(x: l1 + 37, y: 225)); both(9)
            fun("I walk over and get water; my teammate sees the cup", office.myDrink == "water" && mate.walkers[id(1)]?.person.drink == "water" && OfficePlan.atDrinks(office.walkers[id(1)]!.position, 1))
            both(OfficeStore.drinkSeconds)
            fun("the cup is finished in the end", office.myDrink == nil)

            office.click(CGPoint(x: l1 + 118, y: 229)); both(8)
            fun("I pick up the ball on both screens", office.isHoldingBall && mate.balls[1].holder == id(1) && mine == 1)
            let him = office.walkers[id(2)]!.position
            fun("pointing at a teammate offers a throw", office.thing(at: CGPoint(x: him.x, y: him.y - 12)) == .person(id(2)))
            office.click(CGPoint(x: him.x, y: him.y - 12)); both(3)
            fun("thrown to my teammate", !office.isHoldingBall && mate.isHoldingBall && office.balls[1].holder == id(2))
            mate.click(CGPoint(x: l1 + 90, y: 150)); both(3)
            fun("kicked onto the floor, same place on both", office.balls[1].holder == nil && office.balls[1].rest == mate.balls[1].rest && hypot(office.balls[1].rest.x - l1 - 90, office.balls[1].rest.y - 150) < 5)
            // Both grab it before either hears of the other.
            var held: [(OfficeStore, OfficeSignal)] = []
            office.send = { held.append((mate, wire($0))) }
            mate.send = { held.append((office, wire($0))) }
            let grab = office.balls[1].rest
            office.click(CGPoint(x: grab.x, y: grab.y - 5)); mate.click(CGPoint(x: grab.x, y: grab.y - 5)); both(8)
            let crossed = held.count
            held.forEach { $0.0.receive($0.1) }; both(1)
            fun("grabbed at once (\(crossed) moves): both agree who has it", crossed == 2 && office.balls[1].holder != nil && office.balls[1].holder == mate.balls[1].holder && office.isHoldingBall != mate.isHoldingBall)
            office.send = { mate.receive(wire($0)) }
            mate.send = { office.receive(wire($0)) }
            if !office.isHoldingBall { let at = office.ballPlace(office.balls[1], now.timeIntervalSinceReferenceDate); office.click(CGPoint(x: at.ground.x, y: at.ground.y - at.height - 5)); both(6) }
            fun("taking the ball from someone", office.isHoldingBall)
            people[0].room = 0; both(6)
            fun("leaving drops it in the room", office.balls[1].holder == nil && mate.balls[1].holder == nil && OfficePlan.room(at: mate.balls[1].rest) == 1 && !office.isHoldingBall)
            office.receive(OfficeSignal(kind: "ball", from: id(5), x: 9999, y: 1, room: 1, n: 99))
            office.receive(OfficeSignal(kind: "ball", from: id(5), x: 300, y: 330, room: 7, n: 99))
            fun("nonsense about balls ignored", office.balls.allSatisfy { $0.n < 90 })

            office.click(CGPoint(x: 356, y: 296)); both(6)
            fun("I lie down on the sofa, seen by my teammate", office.myLie && mate.walkers[id(1)]?.person.lie == true && mate.walkers[id(1)]?.goal == office.walkers[id(1)]?.goal && office.walkers[id(1)]?.isSeated == true)
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("fun-lie.png"))
            // The call's buttons, as they are in a room.
            team.call = CallState(room: "selftest", number: 1, connected: [], isConnecting: false)
            team.toggleHand()
            try? await Task.sleep(for: .seconds(0.5))
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("fun-call.png"))
            check("raising my hand from the office", team.isHandRaised)
            team.toggleHand()
            team.call = nil
            showPopover()
            try? await Task.sleep(for: .seconds(1))
            await snap(popover.contentViewController?.view.window, to: folder.appendingPathComponent("fun-panel.png"))
            popover.performClose(nil)
            office.key(.down, down: true); both(0.5); office.key(.down, down: false); both(0.5)
            fun("getting up with the keys", !office.myLie && people[0].room == 0)
            office.click(CGPoint(x: 26, y: 280)); both(6)
            fun("coffee in the lounge", office.myDrink == "coffee")
            people[0].room = 3; both(9)
            office.click(CGPoint(x: OfficePlan.bed.x, y: OfficePlan.bed.y)); both(8)
            fun("the daybed in room 3", office.myLie && office.walkers[id(1)]?.goal == OfficePlan.bed && mate.walkers[id(1)]?.goal == OfficePlan.bed)
            office.react(.heart); both(0.5)
            fun("a reaction shows on both screens", office.showing(id(1), now.timeIntervalSinceReferenceDate)?.kind == .heart && mate.showing(id(1), now.timeIntervalSinceReferenceDate)?.kind == .heart)
            both(3)
            fun("and ends", mate.showing(id(1), now.timeIntervalSinceReferenceDate) == nil && office.myReaction == nil)
            fun("nothing I used joined a call", joins.isEmpty)

            // Round one: lights, hoop, rock paper scissors, pet.
            office.stop()
            @MainActor func click(_ s: OfficeStore, _ x: Double, _ y: Double) { s.click(CGPoint(x: x, y: y)) }
            fun("the pet's places are open floor", OfficePet.haunts.allSatisfy { OfficePlan.isOpen($0) })
            people[0].room = 1; people[1].room = 1; both(10)
            click(office, l2 + 6, 50); both(0.2)
            fun("a lamp in a room I'm not in does nothing", office.isOn(.lamp, 2) && joins.isEmpty)
            click(office, l1 + 6, 50); both(1)
            fun("lamp off: dark on both screens", !mate.isOn(.lamp, 1) && mate.light[1] == 0 && office.light[1] == 0 && mate.light[2] == 1)
            click(mate, l1 + 6, 50); click(mate, l1 + 108, 9); click(office, l1 + 172, 50); both(1)
            fun("lamp, party lights and fan together", office.isOn(.lamp, 1) && office.isOn(.party, 1) && office.isOn(.fan, 1) && mate.isOn(.fan, 1) && mate.play.party[1] == 1 && office.light[1] == 1)
            // Someone who opens their office late hears it all.
            let late = OfficeStore()
            late.myID = { id(9) }
            let hello = wire(OfficeSignal(kind: "hi", from: id(9), balls: late.balls.map(\.n), records: late.play.records.mapValues(\.n)))
            let told = office.missed(hello) { _ in true } + mate.missed(hello) { _ in true }
            told.forEach { late.receive(wire($0)) }
            fun("someone who comes later catches up (\(told.count) messages)", late.isOn(.party, 1) && late.isOn(.fan, 1) && late.balls[1].n == office.balls[1].n)
            fun("then there's nothing left to tell", office.missed(wire(OfficeSignal(kind: "hi", from: id(9), balls: late.balls.map(\.n), records: late.play.records.mapValues(\.n)))) { _ in true }.isEmpty)
            fun("0.3.17 saying hi is fine", office.missed(OfficeSignal(kind: "hi", from: id(9))) { _ in true }.isEmpty)
            office.receive(OfficeSignal(kind: "set", from: id(5), record: OfficeRecord(key: "light1", n: 99, by: id(5), v: [1])))
            office.receive(OfficeSignal(kind: "set", from: id(5), record: OfficeRecord(key: "pet", n: 99, by: id(5), v: [1, 9999, 3, 0])))
            office.receive(OfficeSignal(kind: "set", from: id(5), record: OfficeRecord(key: "other", n: 99, by: id(5), v: [])))
            fun("nonsense about the rest ignored", office.play.records.values.allSatisfy { $0.n < 90 })

            joins = []
            people[0].room = 0; people[1].room = 0; both(12)
            var dice = [0.0, 0.5]
            office.play.random = { dice.isEmpty ? 0.5 : dice.removeFirst() }
            click(office, 128, 250); both(8)
            fun("clicking the hoop fetches the ball", office.isHoldingBall && mate.balls[0].holder == id(1))
            let before0 = office.hoopScore
            click(office, 128, 250); both(1.2)
            for style in OfficeStyle.allCases {
                office.style = style; office.hourOverride = 12
                if let image = office.picture(now: now) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("hoop-\(style.rawValue).png")) }
            }
            office.style = .office
            both(2)
            fun("a basket counts for the team", office.hoopScore > before0 && mate.hoopScore == office.hoopScore && OfficePlan.isOpen(office.balls[0].rest) && office.balls[0].rest == mate.balls[0].rest)
            let scored = office.hoopScore
            click(office, 128, 250); both(8)
            dice = [0.99, 0.1, 0.5]
            click(office, 128, 250); both(3)
            fun("a miss doesn't", office.hoopScore == scored && office.balls[0].holder == nil && OfficePlan.room(at: office.balls[0].rest) == 0)
            fun("closer is easier", OfficeStore.chance(CGPoint(x: 150, y: 310)) > 0.85 && OfficeStore.chance(CGPoint(x: 500, y: 320)) < 0.2)

            // Rock paper scissors
            both(3)
            @MainActor func body(_ s: OfficeStore, _ n: Int) -> CGPoint { let w = s.walkers[id(n)]!; return CGPoint(x: w.position.x, y: w.position.y - 12) }
            office.click(body(office, 2)); both(5)
            fun("I go over to challenge someone", office.prompt == .pick(id(2)) && hypot(office.walkers[id(1)]!.position.x - office.walkers[id(2)]!.position.x, office.walkers[id(1)]!.position.y - office.walkers[id(2)]!.position.y) < 45)
            office.pick(.paper); both(0.3)
            fun("they're asked", mate.prompt == .asked(id(1)) && office.prompt == .waiting(id(2)))
            fun("my move isn't given away", mate.play.challenge?.mine == nil && mate.play.reveals.isEmpty)
            mate.pick(.rock); both(1.5)
            let mt = now.timeIntervalSinceReferenceDate
            fun("paper beats rock on both screens", office.duel(id(1), mt)?.result == 1 && office.duel(id(2), mt)?.result == -1 && mate.duel(id(1), mt)?.result == 1 && mate.duel(id(2), mt)?.move == .rock && office.note?.hasPrefix("You win") == true && office.prompt == nil && mate.prompt == nil)
            for style in OfficeStyle.allCases {
                office.style = style
                if let image = office.picture(now: now) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("rps-\(style.rawValue).png")) }
            }
            office.style = .office
            both(5)
            fun("then it's over", office.duel(id(1), now.timeIntervalSinceReferenceDate) == nil && office.note == nil)
            office.offerGame(to: id(2)); both(4); office.pick(.rock); both(0.3); mate.dismissPrompt(); both(0.3)
            fun("they can say no", office.prompt == nil && office.play.challenge == nil && office.note?.contains("can't play") == true)
            office.offerGame(to: id(2)); both(1); office.pick(.rock); both(18)
            fun("no answer ends it", office.prompt == nil && mate.prompt == nil && office.note?.contains("didn't answer") == true)
            // Both ask at the same moment.
            var crossing: [(OfficeStore, OfficeSignal)] = []
            office.send = { crossing.append((mate, wire($0))) }; mate.send = { crossing.append((office, wire($0))) }
            office.offerGame(to: id(2)); mate.offerGame(to: id(1)); both(0.1); office.pick(.scissors); mate.pick(.paper)
            while !crossing.isEmpty { let next = crossing.removeFirst(); next.0.receive(next.1) }
            both(1.5)
            let ct = now.timeIntervalSinceReferenceDate
            fun("asked at once: one game, same result", office.duel(id(1), ct)?.result == 1 && mate.duel(id(1), ct)?.result == 1 && office.play.reveals.count == 1 && mate.play.reveals.count == 1 && office.play.challenge == nil && mate.play.challenge == nil)
            office.send = { mate.receive(wire($0)) }; mate.send = { office.receive(wire($0)) }
            let six = people[6].room; both(4); office.offerGame(to: id(7))
            fun("not when they're on Do Not Disturb", six == 0 && office.prompt == nil && office.note?.contains("Do Not Disturb") == true)

            // The pet
            for s in [office, mate] { s.play.petStays = CGPoint(x: 236, y: 306) }
            both(9)
            fun("the pet is in the same place on both", office.play.pet.position == mate.play.pet.position && office.petZone == 0)
            click(office, 236, 299); both(5)
            fun("clicking it asks what to do", office.prompt == .pet)
            office.carePet(1); both(0.5)
            fun("petting shows for both", office.play.pet.act == 1 && mate.play.pet.act == 1)
            office.carePet(2); both(1)
            fun("feeding shows for both", { if case .eat = mate.petPose(now.timeIntervalSinceReferenceDate) { true } else { false } }())
            for style in OfficeStyle.allCases {
                office.style = style
                if let image = office.picture(now: now) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("pet-\(style.rawValue).png")) }
            }
            office.style = .office
            click(office, office.play.pet.position.x, office.play.pet.position.y - 7); office.callPet()
            people[0].room = 1; both(14)
            fun("it follows me into a room, on both screens", office.petZone == 1 && mate.petZone == 1 && mate.petFollows == id(1))
            office.callPet(); for s in [office, mate] { s.play.petStays = nil }; both(60)
            fun("then wanders by itself, the same on both", office.petFollows == nil && office.play.pet.goal == mate.play.pet.goal && hypot(office.play.pet.position.x - mate.play.pet.position.x, office.play.pet.position.y - mate.play.pet.position.y) < 2)
            for s in [office, mate] { s.play.petStays = CGPoint(x: l2 + 90, y: 140) }
            fun("none of it joined a call", joins.isEmpty)

            // One picture with everything going on, in both looks.
            people[0].room = 1; people[1].room = 1; both(9)
            people[2].room = 1; people[2].drink = "water"; people[3].react = "party"; people[4].react = "heart"; people[5].react = "laugh"
            people[6].lie = true; people[6].target = OfficePlan.spots(0)[1].point; people[7].room = 0; people[7].drink = "coffee"; people[7].target = CGPoint(x: 240, y: 334)
            people[8].room = 3; people[8].lie = true; people[8].target = OfficePlan.bed
            office.click(CGPoint(x: 85, y: 215)); mate.click(CGPoint(x: 112, y: 215)); both(9)
            for i in [3, 4, 5] { people[i].reactN += 1 }
            office.react(.five); both(0.5)
            office.hover(CGPoint(x: l1 + 37, y: 225))
            for style in OfficeStyle.allCases {
                office.style = style
                office.hourOverride = 12
                if let image = office.picture(now: now) {
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("fun-\(style.rawValue).png"))
                }
            }
            office.hover(nil)
            office.style = .office; office.hourOverride = nil
            office.prompt = .asked(id(2))
            // The party on the real window (its lights aren't part of the picture).
            office.roster = { people }
            office.start(); try? await Task.sleep(for: .seconds(1.5))
            office.prompt = .asked(id(2))
            try? await Task.sleep(for: .seconds(0.4))
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("party.png"))
            office.stop(); office.prompt = nil
            for i in people.indices { people[i].react = nil; people[i].lie = false; people[i].drink = nil; people[i].target = nil }
            people[2].room = 1; people[7].room = 0; people[8].room = 0
            office.roster = { people }
            office.send = { _ in }

            office.start()
            try? await Task.sleep(for: .seconds(0.3))
            people[0].room = 2; people[1].room = 1; people[3].sharing = true; people[8].room = 3
            try? await Task.sleep(for: .seconds(1.5))
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("office-moving.png"))

            // The island: the same people in the same places, at four times of day.
            let before = office.walkers.mapValues(\.goal)
            office.style = .island
            people[8].room = 0
            for (name, hour) in [("morning", 7.0), ("day", 12), ("sunset", 18.5), ("night", 23)] {
                office.hourOverride = hour
                try? await Task.sleep(for: .seconds(1))
                await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("island-\(name).png"))
            }
            check("same places on the island", office.walkers.allSatisfy { $0.key == people[8].id || before[$0.key] == $0.value.goal })
            let islandBegan = Date()
            for n in 0 ..< 60 { _ = office.picture(now: Date() + Double(n) / 30) }
            print(String(format: "OFFICE-SELFTEST one island picture takes %.1f ms", Date().timeIntervalSince(islandBegan) / 60 * 1000))
            office.hourOverride = nil
            // For comparing with the Windows app: the island without people, at a fixed moment.
            for hour in [7, 12, 18.5, 23] {
                let sky = IslandSky.at(hour: hour), m = Pixmap(IslandScenery.width, IslandScenery.height), t = 1234.5
                m.copy(from: IslandScenery.ground(sky))
                IslandScenery.clouds(m, sky, t)
                m.blit(IslandScenery.roof(sky), 0, 0)
                IslandScenery.sea(m, sky, t)
                m.originX = IslandScenery.left; m.originY = IslandScenery.top
                IslandScenery.beachAnimals(m, t)
                for prop in IslandScenery.props { m.blit(prop.picture, prop.x, prop.top) }
                m.originX = 0; m.originY = 0
                IslandScenery.gulls(m, sky, t)
                try? Data(bytes: m.px, count: m.width * m.height * 4).write(to: folder.appendingPathComponent("island-\(hour).rgba"))
            }
            if !demo { exit(0) }

            // The preview: rooms are pretend calls, and teammates play along.
            OfficeSounds.isOn = true
            office.style = .office
            @MainActor func enter(_ n: Int) { people[0].room = n; team.call = n == 0 ? nil : CallState(room: "preview", number: n, connected: [], isConnecting: false) }
            office.join = { enter($0) }
            office.leave = { enter(0) }
            enter(1)
            people[1].room = 1; people[2].room = 1; people[8].room = 0
            for i in people.indices { people[i].drink = nil; people[i].lie = false; people[i].react = nil }
            office.play = OfficePlayState()
            office.note = nil
            office.prompt = nil
            office.send = { s in
                guard s.kind == "rps", let to = s.to else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.6))
                    if s.stage == "ask" { office.receive(OfficeSignal(kind: "rps", from: to, to: id(1), game: s.game, stage: "answer", pick: .random(in: 0 ... 2))) }
                    if s.stage == "answer" { office.receive(OfficeSignal(kind: "rps", from: to, to: id(1), game: s.game, stage: "show", pick: .random(in: 0 ... 2), pick2: s.pick)) }
                }
            }
            var tick = 0
            while true {
                try? await Task.sleep(for: .seconds(2.5))
                tick += 1
                for ball in office.balls {
                    guard let has = ball.holder, has != id(1), let w = office.holder(of: ball) else { continue }
                    let back = people[0].room == ball.zone
                    let to = back ? office.walkers[id(1)]?.position ?? ball.rest : OfficePlan.ballHome(ball.zone)
                    office.receive(OfficeSignal(kind: "ball", from: has, x: OfficePlan.isOpen(to) ? to.x : ball.rest.x, y: OfficePlan.isOpen(to) ? to.y : ball.rest.y,
                                                    room: ball.zone, n: ball.n + 1, by: has, holder: back ? id(1) : nil, fx: w.position.x, fy: w.position.y))
                }
                let who = 1 + tick * 5 % 8
                people[who].react = OfficeReaction.allCases[tick % 6].rawValue; people[who].reactN += 1
                if tick % 8 == 3 { people[2].target = OfficePlan.drinkSpots(1)[1] }
                if tick % 8 == 5 { people[2].drink = "water"; people[2].target = nil }
                if tick % 24 == 0 { people[2].drink = nil }
                if tick % 24 == 10, let near = people.dropFirst().first(where: { $0.room == people[0].room && !$0.dnd }) {
                    office.receive(OfficeSignal(kind: "rps", from: near.id, to: id(1), game: UUID().uuidString, stage: "ask"))
                }
                if tick % 12 == 6 { people[7].lie.toggle() }
            }
        }
    }

    private func snap(_ window: NSWindow?, to url: URL) async {
        guard let window, let content = try? await SCShareableContent.current,
              let sc = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { print("GAMES-SELFTEST no snapshot for \(url.lastPathComponent)"); return }
        let config = SCStreamConfiguration()
        config.width = Int(sc.frame.width) * 2
        config.height = Int(sc.frame.height) * 2
        config.showsCursor = false
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: sc), configuration: config) else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif

extension AppDelegate: NSWindowDelegate {
    /// Closing the window hides it; the app keeps running so calls still ring.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}

/// How the app shows itself, chosen in Settings → App Style.
enum AppStyle: String, CaseIterable {
    case menuBar, window

    static let key = "appStyle"

    static var current: AppStyle {
        UserDefaults.standard.string(forKey: key).flatMap(AppStyle.init(rawValue:)) ?? .menuBar
    }

    var title: String {
        switch self {
        case .menuBar: "Menu Bar"
        case .window: "Window and Dock"
        }
    }
}
