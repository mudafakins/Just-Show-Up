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
            GamesWindow.shared.show(team.games)
            team.games.tab = .office
            try? await Task.sleep(for: .seconds(1.2))
            await snap(GamesWindow.shared.nsWindow, to: folder.appendingPathComponent("office.png"))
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

            office.start()
            try? await Task.sleep(for: .seconds(0.3))
            people[0].room = 2; people[1].room = 1; people[3].sharing = true; people[8].room = 3
            try? await Task.sleep(for: .seconds(1.5))
            await snap(GamesWindow.shared.nsWindow, to: folder.appendingPathComponent("office-moving.png"))

            // The island: the same people in the same places, at four times of day.
            let before = office.walkers.mapValues(\.goal)
            office.style = .island
            people[8].room = 0
            for (name, hour) in [("morning", 7.0), ("day", 12), ("sunset", 18.5), ("night", 23)] {
                office.hourOverride = hour
                try? await Task.sleep(for: .seconds(1))
                await snap(GamesWindow.shared.nsWindow, to: folder.appendingPathComponent("island-\(name).png"))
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
                IslandScenery.fanBlades(m, t)
                m.originX = 0; m.originY = 0
                IslandScenery.gulls(m, sky, t)
                try? Data(bytes: m.px, count: m.width * m.height * 4).write(to: folder.appendingPathComponent("island-\(hour).rgba"))
            }
            if !demo { exit(0) }
        }
    }

    private func snap(_ window: NSWindow?, to url: URL) async {
        guard let window, let content = try? await SCShareableContent.current,
              let sc = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { print("GAMES-SELFTEST no snapshot for \(url.lastPathComponent)"); return }
        let config = SCStreamConfiguration()
        config.width = Int(sc.frame.width) * 2
        config.height = Int(sc.frame.height) * 2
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
