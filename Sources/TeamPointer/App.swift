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
        JoinSelfTest.runIfAsked()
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

        // Just updated because I asked: say so, and go back to the room I was in.
        if let back = AfterUpdate.take() {
            team.afterUpdate = back
            showUpdateMessage("Updated to version \(Updater.currentVersion).")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.showPopover() }
        }

        // Being rung opens the panel so the ring is right there.
        team.onRing = { [weak self] in self?.showForRing() }

        updater.onMessage = { [weak self] message in self?.showUpdateMessage(message) }
        updater.beforeRestart = { [weak self] in await self?.team.prepareForUpdate() }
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
        runFestiveSelfTestIfAsked()
        runBoardSelfTestIfAsked()
        runUpdateSelfTestIfAsked()
        #endif
        #if DEBUG
        RingSelfTest.runIfAsked(team: team)
        #endif
    }

    /// Update messages go in the panel's notice line and don't stay for ever.
    private func showUpdateMessage(_ message: String) {
        team.notice = message.isEmpty ? nil : message
        guard !message.isEmpty, !message.hasPrefix("Downloading") else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if self?.team.notice == message { self?.team.notice = nil }
        }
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
    /// plays table tennis against the computer, saves pictures and quits.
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
            let office = games.office
            office.myID = { me }
            office.roster = { [(me, "Prady", 0xff5c8a, 0), (bot, "Akshat", 0x4d8dff, 1)].map { p in
                var one = OfficePerson(id: p.0, name: p.1, shirt: p.2, room: 1)
                if office.screen == .arcade || office.screen == .game(.four, 2) || office.screen == .game(.darts, 2) { one.room = 2 }
                if office.isAtTableTennis { one.room = 2; one.target = OfficeGame.tableTennis.spots(2)[p.3] }
                return one
            } }
            office.send = { _ in }
            office.sayHi = {}
            // A teammate's flip opens the office by itself, but never moves my view.
            office.step(now: Date())
            games.receive(try! JSONEncoder().encode(GameMessage(t: .coin, heads: true, flip: "test")), from: bot)
            print("GAMES-SELFTEST a teammate's flip: window \(OfficeWindow.shared.nsWindow?.isVisible == true) screen \(String(describing: office.screen)) invite \(office.coinInvite ?? "none")")
            try? await Task.sleep(for: .seconds(0.5))
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("coin-note.png"))
            try? await Task.sleep(for: .seconds(GameStore.flipDuration))
            print("GAMES-SELFTEST and the note goes again: \(office.coinInvite == nil && office.screen == nil)")
            team.showOffice()
            office.screen = .game(.coin, 1)
            try? await Task.sleep(for: .seconds(0.5))
            for round in 1 ... 2 {
                games.flipCoin()
                let start = Date()
                for (label, at) in [("rising", 0.2), ("top", 0.6), ("falling", 1.05), ("bounce", 1.4), ("settled", 2.5)] {
                    try? await Task.sleep(for: .seconds(max(0, at - Date().timeIntervalSince(start))))
                    await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("coin\(round)-\(label).png"))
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

            // Gliding in and out
            office.screen = nil; try? await Task.sleep(for: .seconds(0.8))
            office.screen = .game(.darts, 2)
            for at in [0.2, 0.35] { try? await Task.sleep(for: .seconds(at == 0.2 ? 0.2 : 0.15)); await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("glide-\(Int(at * 100)).png")) }
            try? await Task.sleep(for: .seconds(0.6))
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("darts-close.png"))
            for (name, one) in [("arcade", OfficeScreen.arcade), ("four", .game(.four, 2)), ("board", .board(1)), ("table-empty", .game(.tableTennis, 2))] {
                office.screen = one; try? await Task.sleep(for: .seconds(0.9))
                await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent(name + "-close.png"))
            }

            // Table tennis against each computer level, with a pretend me who follows the ball.
            office.screen = .game(.tableTennis, 2)
            let game = games.tableTennis
            games.isInRoom = { false }
            /// Follows the ball and hits it when it's there, a little off each time.
            var off = 0.0, wasSwinging = false, wasFar = true, misses = false
            @MainActor func playOn() {
                let b = game.ball
                game.pointer(at: PongPoint(x: b.x + off, y: min(b.y, -0.05), z: 0))
                let swinging = game.swingStart(me).map { TableTennisGame.time().timeIntervalSince($0) < Pong.swingTime } ?? false
                if wasSwinging, !swinging { off = Double.random(in: -0.12 ... 0.12) }
                wasSwinging = swinging
                if game.phase == .serving, game.server == me, Int.random(in: 0 ..< 40) == 0 { game.swing() }
                if b.y > Pong.net { wasFar = true } else if wasFar { wasFar = false; misses = Int.random(in: 0 ..< 6) == 0 } // like a person
                if game.phase == .playing, !misses, b.y < 0.18, hypot(b.x - game.posA.x, b.y - game.posA.y) < 0.18 { game.swing() }
            }
            let player = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in MainActor.assumeIsolated { playOn() } }
            RunLoop.main.add(player, forMode: .common)
            for level in ComputerLevel.allCases {
                if game.isPlayer { game.leaveTable() }
                game.playComputer(level)
                try? await Task.sleep(for: .seconds(4.3))
                await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("table-\(level.rawValue).png"))
            }
            // Whole matches, with the clock running fast.
            var ahead = 0.0
            let sounds = OfficeSounds.isOn
            OfficeSounds.isOn = false
            let from = Date()
            TableTennisGame.time = { from.addingTimeInterval(ahead) }
            for level in ComputerLevel.allCases {
                var points = 0, mine = 0, over = 0, won = 0, serves = 0, badServes = 0, longest = 0, seconds = 0.0
                for _ in 0 ..< 4 {
                    if game.isPlayer { game.leaveTable() }
                    game.playComputer(level)
                    var far = false, rally = 0, before = (game.phase, 0)
                    for _ in 0 ..< 60 * 400 where game.phase != .over {
                        ahead += 1.0 / 60; seconds += 1.0 / 60; playOn(); game.step()
                        if game.phase == .playing { if before.0 != .playing { serves += 1; far = game.server != me; rally = 0 }; if (game.ball.y > Pong.net) != far { far.toggle(); rally += 1; over += 1; longest = max(longest, rally) } }
                        let total = game.scoreA + game.scoreB
                        if total > before.1, rally == 0 { badServes += 1 }
                        before = (game.phase, total)
                    }
                    points += game.scoreA + game.scoreB; mine += game.scoreA; if game.winner == me { won += 1 }
                }
                print(String(format: "GAMES-SELFTEST four matches, %@: I won %d, %d of %d points, over the net %.1f times a point (longest %d), %d serves, %d of them bad, %.0f s a match", level.rawValue, won, mine, points, Double(over) / Double(max(1, points)), longest, serves, badServes, seconds / 4))
            }
            // Two people on two computers: two copies of the game, talking the way the app does,
            // some of the quick updates lost on the way.
            do {
                let ids = [UUID(), UUID(), UUID()], stores = [GameStore(), GameStore(), GameStore()] // the third watches
                for (n, s) in stores.enumerated() {
                    s.myID = { ids[n] }; s.isInRoom = { true }; s.roomPeers = { Set(ids).subtracting([ids[n]]) }
                    s.send = { m, reliable in
                        guard reliable || Int.random(in: 0 ..< 10) > 0 else { return }
                        let data = try! JSONEncoder().encode(m)
                        for (k, other) in stores.enumerated() where k != n { other.receive(data, from: ids[n]) }
                    }
                }
                let one = stores[0].tableTennis, two = stores[1].tableTennis, watcher = stores[2].tableTennis
                one.play(); two.play()
                var apart = 0, seconds = 0.0, wasOn = [true, true], skip = [false, false]
                for _ in 0 ..< 60 * 600 where one.phase != .over {
                    ahead += 1.0 / 60; seconds += 1.0 / 60
                    for (n, g) in [one, two].enumerated() {
                        let b = g.ballNow(TableTennisGame.time()), mine = n == 0 ? b.y < Pong.net : b.y > Pong.net, end = n == 0 ? min(b.y, -0.05) : max(b.y, Pong.length + 0.05)
                        if mine, !wasOn[n] { skip[n] = Int.random(in: 0 ..< 6) == 0 }
                        wasOn[n] = mine
                        g.pointer(at: PongPoint(x: b.x, y: end, z: 0))
                        if g.phase == .serving, g.server == ids[n], Int.random(in: 0 ..< 40) == 0 { g.swing() }
                        if g.phase == .playing, !skip[n], n == 0 ? b.y < 0.15 : b.y > Pong.length - 0.15 { g.swing() }
                    }
                    for g in [one, two, watcher] { g.step() }
                    if one.scoreA != two.scoreA || one.scoreB != two.scoreB || one.scoreA != watcher.scoreA { apart += 1 }
                }
                print("GAMES-SELFTEST two people: \(one.scoreA) : \(one.scoreB) in \(Int(seconds)) s, over on all three \([one, two, watcher].allSatisfy { $0.phase == .over && $0.winner == one.winner }), scores apart \(apart) times, side B sees it turned \(two.viewFromB && !one.viewFromB && !watcher.viewFromB)")
                two.playAgain(); print("GAMES-SELFTEST play again from side B: \(one.phase == .serving && two.phase == .serving && one.scoreA == 0)")
                two.leaveTable(); print("GAMES-SELFTEST one leaves, the other wins: \(one.b == nil && watcher.b == nil && one.phase == .over && one.winner == ids[0])")
                one.leaveTable()
            }
            TableTennisGame.time = { Date() }
            OfficeSounds.isOn = sounds
            if game.isPlayer { game.leaveTable() }; game.playComputer(.easy); try? await Task.sleep(for: .seconds(1))
            if let image = office.picture(now: Date()) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("room-table.png")) }
            // Two people: I'm on side B, so the table is drawn turned round.
            player.invalidate()
            if game.isPlayer { game.leaveTable() }
            game.a = bot
            game.b = me
            game.phase = .playing
            try? await Task.sleep(for: .seconds(0.5))
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("table-side-b.png"))
            print("GAMES-SELFTEST as side B: viewFromB=\(game.viewFromB)")
            print("GAMES-SELFTEST open before closing: \(String(describing: office.screen)) window \(OfficeWindow.shared.nsWindow?.isVisible == true)")
            office.screen = nil
            print("GAMES-SELFTEST closing it leaves the table: \(!game.isPlayer)")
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
            office.savesChoices = false
            office.play.petStays = CGPoint(x: 418, y: 306); office.play.onlyDog = true
            office.join = { joins.append($0); people[0].room = $0 }
            office.leave = { joins.append(0); people[0].room = 0 }

            // Every seat and standing spot can be reached from the beach without crossing furniture; the boat's from the pier.
            var bad = 0
            for room in 0 ... 3 {
                for spot in OfficePlan.spots(room) {
                    var at = CGPoint(x: 206, y: 330)
                    let way = OfficePlan.path(from: at, to: spot.point)
                    for (n, p) in way.enumerated() {
                        let last = n == way.count - 1
                        if !(last ? hypot(p.x - at.x, p.y - at.y) < (room == 0 ? 190 : 24) || OfficePlan.clearLine(at, p) : OfficePlan.clearLine(at, p)) { bad += 1 }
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
            check("arrived on the beach, Room 3", office.walkers[id(2)].map { OfficePlan.room(at: $0.position) == 3 && $0.isSeated } == true)
            check("whoever is in no room sits in the boat", [7, 8, 9].allSatisfy { office.walkers[id($0)].map { $0.isSeated && OfficePlan.isBoat($0.position) } == true })
            // Ten in the boat at once, each on a seat of their own.
            let some = people
            for n in 10 ... 16 { people.append(OfficePerson(id: id(n), name: "Guest \(n)", shirt: 0x4d8dff + n * 0x1100, room: 0)) }
            run(14)
            let aboard = people.filter { $0.room == 0 }.compactMap { office.walkers[$0.id] }.filter { $0.isSeated && OfficePlan.isBoat($0.position) }
            check("ten fit in the boat, nobody on another's seat", aboard.count == 10 && Set(aboard.map { "\($0.position)" }).count == 10)
            if let image = office.picture(now: now) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("boat-full.png")) }
            people = some; run(1)

            // Me: out of my chair with the keys, through the door, onto the beach.
            office.click(CGPoint(x: 141, y: 214)); run(5)
            check("click on the floor walks there", office.walkers[id(1)].map { hypot($0.position.x - 141, $0.position.y - 214) < 3 } == true && joins.isEmpty)
            office.key(.down, down: true); run(0.8); office.key(.down, down: false); run(0.5)
            check("walking out of the door goes to Room 3", joins == [3] && people[0].room == 3)
            office.key(.up, down: true); run(1.0); office.key(.up, down: false); run(0.5)
            check("walking back in joins Room 1", joins == [3, 1])
            office.key(.left, down: true); run(4); office.key(.left, down: false)
            check("walls stop me", office.walkers[id(1)].map { OfficePlan.isOpen($0.position) && $0.position.x > 5 } == true && joins == [3, 1])
            // Through the archway into the other room, without going outside.
            office.click(CGPoint(x: 250, y: 140)); run(6)
            office.key(.right, down: true); run(0.9); office.key(.right, down: false); run(0.3)
            check("the archway leads to Room 2", joins == [3, 1, 2] && people[0].room == 2)
            // Down the pier into the boat, and out of it again.
            office.click(CGPoint(x: 390, y: 356)); run(9)
            check("clicking the snow joins Room 3", joins == [3, 1, 2, 3])
            office.key(.down, down: true); run(1); office.key(.down, down: false); run(4)
            check("the end of the pier leaves the call, and I sit in the boat", joins == [3, 1, 2, 3, 0] && office.walkers[id(1)].map { $0.isSeated && OfficePlan.isBoat($0.position) } == true && office.myTarget == nil)
            office.key(.up, down: true); run(0.3); office.key(.up, down: false); run(4)
            check("a tap of a key in the boat joins nothing", joins.count == 5 && office.walkers[id(1)]?.isSeated == true)
            office.click(CGPoint(x: 440, y: 380)); run(1)
            check("nor does clicking in the boat", joins.count == 5)
            people[0].room = 1; run(9); office.click(CGPoint(x: 500, y: 404)); run(12)
            check("clicking the boat leaves the room for it", joins == [3, 1, 2, 3, 0, 0] && office.walkers[id(1)].map { $0.isSeated && OfficePlan.isBoat($0.position) } == true)
            joins = [0, 1]; people[0].room = 1; run(9)
            office.click(CGPoint(x: 316, y: 112)); run(8)
            check("clicking room 2 joins it once", joins == [0, 1, 2] && office.walkers[id(1)].map { OfficePlan.room(at: $0.position) == 2 } == true)
            // Joining from the main panel instead: my old spot is forgotten.
            people[0].room = 3; run(9)
            check("moved by the panel: I walk to a chair in Room 3", office.walkers[id(1)].map { OfficePlan.room(at: $0.position) == 3 && $0.isSeated } == true && office.myTarget == nil)

            // A teammate's shared spot, sent as the app sends it; and nonsense is ignored.
            let sent = try! JSONEncoder().encode(OfficeSignal(kind: "me", from: id(5), x: 380, y: 215, talking: true))
            people[4].target = try! JSONDecoder().decode(OfficeSignal.self, from: sent).target
            run(6)
            check("teammate walks to the spot they sent", office.walkers[id(5)].map { hypot($0.position.x - 380, $0.position.y - 215) < 2 } == true)
            check("off-map spot ignored", OfficeSignal(kind: "me", from: id(5), x: 9999, y: -4).target == nil)
            people[4].target = CGPoint(x: 380, y: 20); run(6)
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
            mate.savesChoices = false
            mate.play.petStays = office.play.petStays; mate.play.onlyDog = true
            mate.myID = { id(2) }
            var mine = 0, theirs = 0
            @MainActor func seen(_ from: OfficeStore, _ me: UUID) -> [OfficePerson] {
                people.map { p in
                    var p = p
                    if p.id == me { p.target = from.myTarget; p.lie = from.myLie; p.drink = from.myDrink; p.react = from.myReaction; p.reactN = from.reactionCount; p.act = from.doing?.act.rawValue; p.item = from.doing?.item; p.itemN = from.doing?.itemN ?? 0 }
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
            fun("the balls lie on open floor", (1 ... 3).allSatisfy { OfficePlan.isOpen(OfficePlan.ballHome($0)) && OfficePlan.room(at: OfficePlan.ballHome($0)) == $0 && OfficePlan.isFree(OfficePlan.ballHome($0)) })
            fun("drinks can be reached", (1 ... 3).allSatisfy { z in OfficePlan.drinkSpots(z).allSatisfy { OfficePlan.isOpen($0) && OfficePlan.room(at: $0) == z } })
            office.click(CGPoint(x: l2 + 35, y: 200)); both(1)
            fun("the water in a room I'm not in does nothing", joins.isEmpty && people[0].room == 1 && office.myDrink == nil)
            office.click(CGPoint(x: l1 + 35, y: 200)); both(9)
            fun("I walk over and get water; my teammate sees the cup", office.myDrink == "water" && mate.walkers[id(1)]?.person.drink == "water" && OfficePlan.atDrinks(office.walkers[id(1)]!.position, 1))
            both(OfficeStore.drinkSeconds)
            fun("the cup is finished in the end", office.myDrink == nil)
            office.click(CGPoint(x: l1 + 14, y: 200)); both(0.6)
            do { office.hourOverride = 12; if let image = office.picture(now: now) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("pantry.png")) }; office.hourOverride = nil }
            both(4.4)
            fun("a coffee from the machine, seen by my teammate", office.myDrink == "mug" && mate.walkers[id(1)]?.person.drink == "mug")
            for (y, snack) in [(186.0, "chips"), (196, "cookies"), (207, "popcorn")] {
                office.click(CGPoint(x: l1 + 56, y: y)); both(5)
                fun("\(snack) from the rack, seen by my teammate", office.myDrink == snack && mate.walkers[id(1)]?.person.drink == snack)
            }

            office.click(CGPoint(x: l1 + 108, y: 213)); both(8)
            fun("I pick up the ball on both screens", office.isHoldingBall && mate.balls[1].holder == id(1) && mine == 1)
            let him = office.walkers[id(2)]!.position
            fun("pointing at a teammate offers a throw", office.thing(at: CGPoint(x: him.x, y: him.y - 12)) == .person(id(2)))
            office.click(CGPoint(x: him.x, y: him.y - 12)); both(3)
            fun("thrown to my teammate", !office.isHoldingBall && mate.isHoldingBall && office.balls[1].holder == id(2))
            mate.click(CGPoint(x: l1 + 150, y: 208)); both(3)
            fun("kicked onto the floor, same place on both", office.balls[1].holder == nil && office.balls[1].rest == mate.balls[1].rest && hypot(office.balls[1].rest.x - l1 - 150, office.balls[1].rest.y - 208) < 5)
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
            people[0].room = 3; both(9)
            fun("leaving drops it in the room", office.balls[1].holder == nil && mate.balls[1].holder == nil && OfficePlan.room(at: mate.balls[1].rest) == 1 && !office.isHoldingBall)
            office.receive(OfficeSignal(kind: "ball", from: id(5), x: 9999, y: 1, room: 1, n: 99))
            office.receive(OfficeSignal(kind: "ball", from: id(5), x: 300, y: 330, room: 7, n: 99))
            fun("nonsense about balls ignored", office.balls.allSatisfy { $0.n < 90 })

            office.click(CGPoint(x: 445, y: 288)); both(6)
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
            fun("getting up with the keys", !office.myLie && people[0].room == 3)
            office.click(CGPoint(x: 26, y: 268)); both(8)
            fun("a coconut on the beach", office.myDrink == "coffee")
            people[0].room = 3; both(9)
            office.click(CGPoint(x: OfficePlan.bed.x, y: OfficePlan.bed.y)); both(8)
            fun("the hammock", office.myLie && office.walkers[id(1)]?.goal == OfficePlan.bed && mate.walkers[id(1)]?.goal == OfficePlan.bed)
            office.react(.heart); both(0.5)
            fun("a reaction shows on both screens", office.showing(id(1), now.timeIntervalSinceReferenceDate)?.kind == .heart && mate.showing(id(1), now.timeIntervalSinceReferenceDate)?.kind == .heart)
            both(3)
            fun("and ends", mate.showing(id(1), now.timeIntervalSinceReferenceDate) == nil && office.myReaction == nil)
            fun("nothing I used joined a call", joins.isEmpty)

            // Round one: lights, hoop, pet.
            office.stop()
            @MainActor func click(_ s: OfficeStore, _ x: Double, _ y: Double) { s.click(CGPoint(x: x, y: y)) }
            for kind in [PetKind.dog, .cat, .penguin] { fun("the \(kind.name)'s places are open floor", kind.haunts.allSatisfy { OfficePlan.isFree($0.point) }) }
            people[0].room = 1; people[1].room = 1; both(10)
            click(office, l2 + 6, 66); both(0.2)
            fun("a lamp in a room I'm not in does nothing", office.isOn(.lamp, 2) && joins.isEmpty)
            click(office, l1 + 6, 66); both(1)
            fun("lamp off: dark on both screens", !mate.isOn(.lamp, 1) && mate.light[1] == 0 && office.light[1] == 0 && mate.light[2] == 1)
            click(mate, l1 + 6, 66); click(mate, l1 + 114, 9); click(office, l1 + 262, 66); both(1)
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
            people[0].room = 2; both(12)
            click(office, l1 + 90, 50); both(1)
            fun("a hoop in a room I'm not in does nothing", joins.isEmpty && !office.isHoldingBall)
            people[0].room = 1; both(10)
            let hoopX = l1 + 90
            var dice = [0.0, 0.5]
            office.play.random = { dice.isEmpty ? 0.5 : dice.removeFirst() }
            click(office, hoopX, 50); both(8)
            fun("clicking the hoop fetches the ball", office.isHoldingBall && mate.balls[1].holder == id(1))
            let before0 = office.hoopScore(1)
            click(office, hoopX, 50); both(1.2)
            do {
                office.hourOverride = 12
                if let image = office.picture(now: now) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("hoop.png")) }
            }
            both(2)
            fun("a basket counts for the team", office.hoopScore(1) > before0 && mate.hoopScore(1) == office.hoopScore(1) && office.hoopScore(2) == 0 && OfficePlan.isOpen(office.balls[1].rest) && office.balls[1].rest == mate.balls[1].rest)
            let scored = office.hoopScore(1)
            click(office, hoopX, 50); both(8)
            dice = [0.99, 0.1, 0.5]
            click(office, hoopX, 50); both(3)
            fun("a miss doesn't", office.hoopScore(1) == scored && office.balls[1].holder == nil && OfficePlan.room(at: office.balls[1].rest) == 1)
            fun("closer is easier", OfficeStore.chance(CGPoint(x: hoopX, y: 118), 1) > 0.85 && OfficeStore.chance(CGPoint(x: l1 + 190, y: 210), 1) < 0.5)

            people[0].room = 3; people[1].room = 3; both(12); joins = []
            // The pet
            for s in [office, mate] { s.play.petStays = CGPoint(x: 206, y: 346) }
            both(9)
            fun("the pet is in the same place on both", office.pet(.dog).position == mate.pet(.dog).position && office.petZone(.dog) == 3)
            click(office, 206, 339); both(5)
            fun("clicking it asks what to do", office.prompt == .pet(.dog))
            office.carePet(.dog, 1); both(0.5)
            fun("petting shows for both", office.pet(.dog).act == 1 && mate.pet(.dog).act == 1)
            office.carePet(.dog, 2); both(1)
            fun("feeding shows for both", { if case .eat = mate.petPose(.dog, now.timeIntervalSinceReferenceDate) { true } else { false } }())
            do {
                if let image = office.picture(now: now) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("pet.png")) }
            }
            click(office, office.pet(.dog).position.x, office.pet(.dog).position.y - 7); office.callPet(.dog)
            people[0].room = 1; both(14)
            fun("it follows me into a room, on both screens", office.petZone(.dog) == 1 && mate.petZone(.dog) == 1 && mate.petFollows(.dog) == id(1))
            office.callPet(.dog); for s in [office, mate] { s.play.petStays = nil }; both(60)
            fun("then wanders by itself, the same on both", office.petFollows(.dog) == nil && office.pet(.dog).goal == mate.pet(.dog).goal && hypot(office.pet(.dog).position.x - mate.pet(.dog).position.x, office.pet(.dog).position.y - mate.pet(.dog).position.y) < 2)
            for s in [office, mate] { s.play.petStays = CGPoint(x: l2 + 150, y: 114) }
            // The others
            // On its own (--animals), beside the rest, because it takes a while.
            let animals = args.contains("--animals")
            for s in [office, mate] { s.play.onlyDog = !animals }
            @MainActor func same(_ kind: PetKind) -> Bool { let a = office.pet(kind), b = mate.pet(kind); return hypot(a.position.x - b.position.x, a.position.y - b.position.y) < 3 && abs(a.lift - b.lift) < 3 }
            var taken = Set<String>()
            @MainActor func petPicture(_ name: String) { guard taken.insert(name).inserted else { return }; office.hourOverride = 12; if let image = office.picture(now: now) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("pet-\(name).png")) }; office.hourOverride = nil }
            people[0].room = 3; people[1].room = 3; both(30)
            var dueUp = 0 // times the cat stays bound for the top of something long enough to get there
            var together = 0, desks = 0, air = 0, slid = 0, dry = 0
            for i in 0 ..< (animals ? 300 : 0) {
                both(1)
                if PetKind.allCases.allSatisfy(same) { together += 1 }
                if office.pet(.cat).lift > 20 { desks += 1 }
                if i % 24 == 0, i < 270, let up = PetKind.cat.haunts.first(where: { $0.point == office.pet(.cat).goal }), up.lift > 20 { dueUp += 1 }
                if case .fly = office.petPose(.parrot, now.timeIntervalSinceReferenceDate) { air += 1 }
                if office.petPose(.penguin, now.timeIntervalSinceReferenceDate) == .slide { slid += 1 }
                let r = office.pet(.ray)
                if !r.isAway, r.along == 0, r.position.y + 44 < OfficePlan.shore(r.position.x) + 44 + 5 { dry += 1 }
                if office.petPose(.cat, now.timeIntervalSinceReferenceDate) == .sleep, office.pet(.cat).lift > 20 { petPicture("nap") }
                if office.petPose(.penguin, now.timeIntervalSinceReferenceDate) == .slide { petPicture("slide") }
                if case .fly = office.petPose(.parrot, now.timeIntervalSinceReferenceDate) { petPicture("fly") }
                if r.along != 0 { petPicture("side") }
            }
            if animals { fun("all animals in the same place on both (\(together) of 300 s; cat up high \(desks) s, due \(dueUp) times, parrot flying \(air) s, penguin sliding \(slid) s, ray on land \(dry) s)", together > 290 && (desks > 0 || dueUp == 0) && air > 5 && slid > 5 && dry == 0) }
            for kind in PetKind.allCases where kind != .dog && animals {
                // To wherever it is; the ray and the parrot come round in time.
                var tries = 0
                while tries < 200, kind == .ray ? (office.pet(.ray).along != 0 || office.pet(.ray).isAway || !(60 ... 500).contains(office.pet(.ray).position.x)) : office.pet(kind).isWalking { both(1); tries += 1 }
                people[0].room = office.petZone(kind); both(people[0].room == office.myRoom ? 0.1 : 0.1); joins = []
                office.meetPet(kind); both(12)
                fun("I meet the \(kind.name)", office.prompt == .pet(kind) && same(kind))
                office.carePet(kind, 1); both(1.2)
                fun("petting it shows for both", office.pet(kind).act == 1 && mate.pet(kind).act == 1)
                petPicture(kind.rawValue)
                office.meetPet(kind); office.carePet(kind, 2); both(1.2)
                fun("and feeding it", office.pet(kind).act == 2 && mate.pet(kind).act == 2)
                office.callPet(kind); people[0].room = 3; both(1); office.click(CGPoint(x: 206, y: 330)); both(16)
                let me = office.walkers[id(1)]!.position, p = office.pet(kind).position
                fun("then it comes along, on both (\(Int(p.x)),\(Int(p.y)) by \(Int(me.x)),\(Int(me.y)))", mate.petFollows(kind) == id(1) && same(kind) && abs(p.x - me.x) < 66 && (kind == .ray || abs(p.y - me.y) < 12))
                if kind == .parrot { fun("on my shoulder", office.pet(.parrot).isCarried && mate.pet(.parrot).isCarried); petPicture("shoulder") }
            }
            if animals { petPicture("train") }
            if animals {
            for kind in PetKind.allCases where kind != .dog { office.callPet(kind) }
            both(70); fun("and all go their own way again, the same on both", PetKind.allCases.allSatisfy { office.petFollows($0) == nil && same($0) })
            office.receive(OfficeSignal(kind: "set", from: id(5), record: OfficeRecord(key: "ray", n: 900, by: id(5), v: [1, 200, 100, 0])))
            office.receive(OfficeSignal(kind: "set", from: id(5), record: OfficeRecord(key: "parrot", n: 900, by: id(5), v: [1, 9000, 100, 0])))
            fun("nonsense about them ignored", office.play.records.values.allSatisfy { $0.n < 900 })
            for s in [office, mate] { s.play.onlyDog = true }
            fun("none of it joined a call", joins.isEmpty)
            exit(0)
            }

            // Round two: music, whiteboards, arcade.
            people[0].room = 1; people[1].room = 1; both(10); joins = []
            click(office, 363, 312); fun("the music player in a room I'm not in does nothing", office.prompt == nil && joins.isEmpty)
            people[0].room = 3; people[1].room = 3; both(10); click(office, 363, 312); fun("mine asks what to play", office.prompt == .music)
            office.putOn(2); both(3)
            let quietWas = (people[1].talking, office.music.tune, office.music.loudness)
            fun("the same tune for everyone in the room, quieter while someone talks", mate.music.tune == 2 && office.tune(in: 3).started == mate.tune(in: 3).started && quietWas.0 && quietWas.1 == 2 && quietWas.2 == OfficeMusic.underTalk)
            people[1].talking = false; both(1)
            fun("louder when nobody talks", office.music.loudness == OfficeMusic.normal)
            office.isMusicMuted = true; both(0.2)
            fun("off just for me", office.music.tune == 0 && mate.music.tune == 2)
            office.isMusicMuted = false
            people[1].room = 2; both(6)
            fun("other rooms don't hear it", mate.music.tune == 0 && office.music.tune == 2)
            people[0].room = 1; people[1].room = 1; people[1].talking = true; both(9)
            fun("no music in the rooms indoors", office.music.tune == 0)

            click(office, l2 + 180, 35); fun("another room's whiteboard stays shut", office.screen == nil && joins.isEmpty)
            click(office, l1 + 200, 35); fun("my room's opens", office.screen == .board(1))
            @MainActor func stroke(_ s: OfficeStore, _ c: Int, _ points: [(Int, Int)]) { for p in points { s.draw(1, p.0, p.1, colour: c) }; s.endLine() }
            stroke(office, 1, (0 ... 90).map { i -> (Int, Int) in let up: Double = 120 * sin(Double(i) / 9); return (80 + i * 4, 300 + Int(up)) })
            stroke(mate, 2, [(520, 120), (900, 120), (900, 460), (520, 460), (520, 120)])
            fun("both draw, both see it", office.play.boards[1].lines.count == 2 && office.play.boards[1].lines == mate.play.boards[1].lines)
            // Lines at the same moment, arriving in different orders.
            var post: [(OfficeStore, OfficeSignal)] = []
            office.send = { post.append((mate, wire($0))) }; mate.send = { post.append((office, wire($0))) }
            stroke(office, 3, [(560, 300), (700, 420), (860, 200)]); stroke(mate, 4, (0 ... 60).map { (200 + $0 * 3, 520 - $0) })
            mate.rub(1, 700, 120)
            post.shuffled().forEach { $0.0.receive($0.1) }
            // Pieces that came too early are made up for by the whole line at the end.
            fun("messages in any order: the same board", office.play.boards[1].lines == mate.play.boards[1].lines && office.play.boards[1].lines.count == 3)
            office.send = { mate.receive(wire($0)) }; mate.send = { office.receive(wire($0)) }
            let later = OfficeStore()
            later.myID = { id(9) }
            @MainActor func hail(_ s: OfficeStore) -> OfficeSignal { wire(OfficeSignal(kind: "hi", from: id(9), balls: s.balls.map(\.n), records: s.play.records.mapValues(\.n), boards: s.boardsKnown)) }
            let news = office.missed(hail(later)) { _ in true } + mate.missed(hail(later)) { _ in true }
            news.forEach { later.receive(wire($0)) }
            fun("someone who comes later gets the board and the music", later.play.boards[1].lines == office.play.boards[1].lines && later.tune(in: 3).tune == 2)
            fun("and then nothing more", office.missed(hail(later)) { _ in true }.isEmpty && mate.missed(hail(later)) { _ in true }.isEmpty)
            office.receive(OfficeSignal(kind: "board", from: id(5), board: .init(room: 7, wipes: 3)))
            office.receive(OfficeSignal(kind: "board", from: id(5), board: .init(room: 1, wipes: 0, lines: [.init(id: "x", by: id(5), n: 1, c: 9, p: [1, 2]), .init(id: "y", by: id(5), n: 1, c: 1, p: [1, 2, 3]), .init(id: "z", by: id(5), n: 1, c: 1, p: [5000, 2])])))
            fun("nonsense on the board ignored", office.play.boards[1].lines.count == 3 && office.play.boards[1].wipes == 0)
            let squiggle: [(Int, Int)] = (0 ... 700).map { i in
                let a = Double(i) / 20, b = Double(i) / 23
                return (500 + Int(450 * cos(a)), 295 + Int(250 * sin(b)))
            }
            stroke(office, 0, squiggle)
            fun("very long lines carry on, on both", office.play.boards[1].lines.count > 4 && office.play.boards[1].lines == mate.play.boards[1].lines && office.play.boards[1].lines.values.allSatisfy { $0.isSane })
            office.rub(1, squiggle[100].0, squiggle[100].1); office.rub(1, squiggle[400].0, squiggle[400].1); office.rub(1, squiggle[650].0, squiggle[650].1)
            let kept = office.play.boards[1]
            office.start(); try? await Task.sleep(for: .seconds(0.8))
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("board.png"))
            office.stop()
            people[0].room = 2; both(3); fun("leaving the room closes it", office.screen == nil)
            people[0].room = 1; both(3)
            mate.wipe(1); office.receive(OfficeSignal(kind: "board", from: id(2), board: .init(room: 1, wipes: 0, lines: Array(kept.lines.values))))
            fun("wiped for everyone, and late lines don't come back", office.play.boards[1].lines.isEmpty && mate.play.boards[1].lines.isEmpty)
            for line in kept.ordered { var l = line; l.by = id(2); mate.play.boards[1].add(l); office.play.boards[1].add(l) }

            // A simple player that always jumps in time: every rooftop must be reachable.
            var worst = 999.0, points: [Int] = []
            for seed in 1 ... 30 as ClosedRange<UInt32> {
                var run = RooftopRun(seed: seed &* 7919)
                run.press(); run.release()
                var played = 0.0
                while run.phase == .running, played < 45 {
                    if run.onRoof { if run.nextEdge < 6 + run.speed * 0.03 { run.press() } else { run.release() } }
                    run.step(1.0 / 60); run.events = []; played += 1.0 / 60
                }
                worst = min(worst, played); points.append(run.score)
            }
            fun(String(format: "the game can always be won (shortest %.0f s, scores %d to %d)", worst, points.min()!, points.max()!), worst >= 45)
            var idle = RooftopRun(seed: 5); idle.press(); idle.release()
            for _ in 0 ..< 1200 { idle.step(1.0 / 60) }
            fun("doing nothing loses", idle.phase == .over)
            people[0].room = 2; both(11); joins = []
            office.click(CGPoint(x: l2 + 94, y: 85)); both(9)
            fun("I walk to the arcade and it opens", office.screen == .arcade && office.someoneAtArcade && mate.someoneAtArcade)
            office.arcadeScore(120); mate.arcadeScore(90)
            fun("the team's best", office.arcadeBest?.score == 120 && mate.arcadeBest?.score == 120 && mate.arcadeBest?.name == "Me")
            office.receive(OfficeSignal(kind: "set", from: id(2), record: OfficeRecord(key: "arcade", n: 80, by: id(2), v: [80], who: id(2))))
            office.receive(OfficeSignal(kind: "set", from: id(2), record: OfficeRecord(key: "arcade", n: 500, by: id(2), v: [70], who: id(2))))
            fun("a lower or made-up score doesn't replace it", office.arcadeBest?.score == 120)
            office.start(); try? await Task.sleep(for: .seconds(0.4))
            office.arcadePress(); office.play.run.release()
            for _ in 0 ..< 60 {
                if office.play.run.onRoof, office.play.run.nextEdge < 14 { office.play.run.press() }
                try? await Task.sleep(for: .seconds(1.0 / 25))
            }
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("arcade.png"))
            office.stop(); office.screen = nil
            fun("none of that joined a call either", joins.isEmpty)
            for (i, tune) in OfficeTune.all.enumerated() {
                let made = Date(), wave = tune.render(), jump = abs(wave[0] - wave[wave.count - 1])
                let power = (wave.reduce(0) { $0 + Double($1) * Double($1) } / Double(wave.count)).squareRoot()
                let peak = wave.map(abs).max()!
                fun(String(format: "tune %d: %.0f s, loud %.2f, seam %.3f, made in %.1f s", i + 1, tune.seconds, power, jump, Date().timeIntervalSince(made)), tune.seconds > 25 && power > 0.05 && peak < 0.9 && jump < 0.08)
                try? Sounds.wav(wave.map { Int16($0 * 30_000) }, rate: OfficeTune.rate).write(to: folder.appendingPathComponent("tune\(i + 1).wav"))
            }

            // Really playing, at no volume: the right place in the tune, then a change, then silence.
            OfficeSounds.isOn = true
            let deck = OfficeMusic()
            deck.isSilentTest = true
            @MainActor func hear(_ tune: Int, _ started: Double, _ seconds: Double) async {
                for _ in 0 ..< Int(seconds * 20) { deck.play(tune, started: started, now: Date().timeIntervalSinceReferenceDate, talking: false, dt: 0.05); try? await Task.sleep(for: .seconds(0.05)) }
            }
            let startedAt = Date().timeIntervalSinceReferenceDate - 100
            await hear(1, startedAt, 3.5)
            let should = (Date().timeIntervalSinceReferenceDate - startedAt).truncatingRemainder(dividingBy: OfficeTune.all[0].seconds)
            fun(String(format: "joining a tune half way: at %.1f s, should be %.1f s", deck.heard?.at ?? -1, should), deck.heard?.tune == 1 && abs((deck.heard?.at ?? -9) - should) < 0.4)
            await hear(2, startedAt, 3); fun("changing the tune", deck.heard?.tune == 2)
            await hear(0, 0, 0.3); fun("stopping it", deck.heard == nil)
            OfficeSounds.isOn = false

            // The games in the rooms.
            people[0].room = 1; people[1].room = 1; both(11); joins = []
            fun("every game can be reached in every room", (1 ... 3).allSatisfy { room in OfficeGame.all(in: room).allSatisfy { $0.spots(room).allSatisfy { OfficePlan.isFree($0) && OfficePlan.room(at: $0) == room } } })
            click(office, l2 + 100, 160); both(3); fun("a table in a room I'm not in does nothing", office.screen == nil && joins.isEmpty)
            for (game, room, x, y) in [(OfficeGame.coin, 1, l1 + 172.0, 215.0), (OfficeGame.tableTennis, 2, l2 + 100.0, 160.0)] {
                people[0].room = room; people[1].room = room; both(11)
                click(office, x, y); both(0.2); click(mate, x, y); both(8)
                fun("I walk to the \(game.title.lowercased()) and it opens, my teammate takes another place", office.screen == .game(game, room) && mate.screen == .game(game, room) && office.myTarget != mate.myTarget)
                office.screen = nil; mate.screen = nil
            }
            office.screen = .game(.tableTennis, 2); people[0].room = 1; both(3); fun("leaving the room closes the game", office.screen == nil)
            // The zoom: all of each thing is in view, and big.
            let places = ([.board(1), .board(2), .arcade, .game(.coin, 1), .game(.four, 2), .game(.darts, 2), .game(.tableTennis, 2)] as [OfficeScreen])
            let badly = places.filter { one in
                var camera = OfficeCamera(); camera.go(to: one, 1000, atOnce: false)
                let begin = camera.view(1000), end = camera.view(1001), r = OfficeCamera.place(OfficeCamera.thing(one), in: end, width: 624)
                let whole = CGRect(x: 0, y: 0, width: 624, height: 480).contains(r) && (one == .game(.coin, 1) || r.height > 300 || r.width > 380)
                camera.go(to: nil, 1001, atOnce: false)
                return begin != OfficeCamera.whole || !whole || camera.view(1002) != OfficeCamera.whole || camera.nearness(1002) != 0 || abs(end.width / end.height - 1.3) > 0.001
            }
            fun("the view glides to every game and back, and all of it fits \(badly)", badly.isEmpty)
            people[0].room = 1; people[1].room = 1; both(11)
            office.screen = .board(1); let stood = office.walkers[id(1)]!.position; click(office, l1 + 140, 215); both(4)
            fun("a click beside it only zooms out", office.screen == nil && office.walkers[id(1)]!.position == stood)
            office.screen = .board(1); people[1].talking = true; people[2].room = 1; people[2].hand = true; both(0.3)
            fun("zoomed in, I'm told who talks or has a hand up", office.heardNow.contains(OfficeHeard(name: "Akshat", hand: false)) && office.heardNow.contains(OfficeHeard(name: "Shazz", hand: true)) && !office.heardNow.contains { $0.name == "Me" })
            people[1].talking = false; people[2].hand = false
            office.screen = .board(1)
            fun("so does walking off with the keys, and Esc", office.zoomKey(123, down: true, again: false, walk: .left) && office.screen == nil)
            office.key(.left, down: false); both(1)
            office.screen = .board(1); fun("Esc closes", office.zoomKey(53, down: true, again: false, walk: nil) && office.screen == nil)
            // At the table: I'm at the near end on my own screen, whichever side I play.
            people[0].room = 2; people[1].room = 2; both(12); joins = []
            office.screen = .game(.tableTennis, 2)
            let table = office.games!, pong = table.tableTennis, asked = table.myID
            table.myID = { id(1) }
            pong.a = id(1); pong.b = id(2); pong.phase = .serving; both(0.2)
            @MainActor func atTable(_ who: Int) -> CGPoint { office.walkers[id(who)].flatMap { office.atTable($0) }?.position ?? .zero }
            let nearA = atTable(1), farA = atTable(2)
            pong.a = id(2); pong.b = id(1)
            let nearB = atTable(1), farB = atTable(2)
            fun("players are at the real table, me nearest", nearA.y > 190 && nearB.y > 190 && farA.y < 140 && farB.y < 140 && farA.y > 100)
            let there = OfficeTable.over(OfficeTable.point(PongPoint(x: 0.3, y: 0.4, z: 0), flipped: true), flipped: true)
            fun("the pointer finds the same place on the table", abs(there.x - 0.3) < 0.001 && abs(there.y - 0.4) < 0.001)
            click(office, 206, 330); both(0.3); fun("a stray click doesn't end the match", office.screen == .game(.tableTennis, 2) && pong.isPlayer)
            office.screen = nil; both(0.3); fun("closing it leaves the table", !pong.isPlayer && atTable(1) == .zero)
            pong.a = nil; pong.b = nil; pong.phase = .lobby
            table.myID = asked
            fun("and none of it joined a call", joins.isEmpty)

            // Round three: campfire, fishing, sandcastle, swimming.
            for i in people.indices.dropFirst(2) { people[i].target = nil; people[i].lie = false }
            people[0].room = 3; people[1].room = 3; office.prompt = nil; mate.prompt = nil; both(12); joins = []
            let every = OfficeActivity.allCases.flatMap(\.spots)
            fun("they're all in Room 3", every.allSatisfy { OfficePlan.isFree($0) && OfficePlan.room(at: $0) ?? 3 == 3 })
            fun("and that can be reached", every.allSatisfy { to in
                let way = OfficePlan.path(from: OfficePlan.ballHome(3), to: to, clear: true)
                return way.last.map { hypot($0.x - to.x, $0.y - to.y) < 1 } ?? false })
            @MainActor func portrait(_ name: String) {
                do {
                    let s = office
                    s.hourOverride = 21
                    if let image = s.picture(now: now) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("relax-\(name).png")) }
                    s.hourOverride = nil
                }
            }
            @MainActor func acts(_ s: OfficeStore, _ who: Int) -> OfficeActivity? { s.effects[id(who)]?.act }
            @MainActor func reach(_ act: OfficeActivity) { office.start(act); mate.start(act); both(9) }
            click(office, 158, 316); click(mate, 158, 316); both(9)
            fun("both at the fire, on both screens", acts(office, 1) == .fire && acts(office, 2) == .fire && acts(mate, 1) == .fire && acts(mate, 2) == .fire && office.myTarget != mate.myTarget)
            portrait("fire")
            fun("the marshmallow is toasting, and my teammate sees it", office.doing?.item == "toast" && mate.effects[id(1)]?.item == "toast")
            office.toast(); both(6.5); office.eat(); both(0.2)
            fun("golden when eaten in time", office.doing?.item == "eat1" && mate.effects[id(1)]?.item == "eat1" && office.note?.contains("golden") == true)
            office.toast(); both(2); office.eat(); let pale = office.doing?.item; both(5); office.toast(); both(11); office.eat()
            fun("pale too early, burnt too late", pale == "eat0" && office.doing?.item == "eat2")
            for i in 2 ... 3 { people[i].room = 3; people[i].target = OfficeActivity.fire.spots[i]; people[i].act = "fire" }
            office.stopDoing(); both(9)
            fun("I can get up again", office.doing == nil && acts(mate, 1) == nil && mate.walkers[id(1)].map { !$0.isWalking } == true)
            people[4].room = 3; people[4].target = OfficeActivity.fire.spots[0]; both(9)
            office.start(.fire); fun("no place left is said kindly", office.doing == nil && office.note?.contains("full") == true)
            for i in 2 ... 4 { people[i].target = nil; people[i].act = nil }

            reach(.fish)
            fun("both fishing, on both screens", acts(office, 1) == .fish && acts(office, 2) == .fish && acts(mate, 1) == .fish && office.myTarget != mate.myTarget)
            for _ in 0 ..< 400 where office.doing?.item != "wait" { both(1.0 / 30) }
            both(0.7); portrait("fish")
            for _ in 0 ..< 400 where office.doing?.item != "wait" { both(1.0 / 30) }
            office.pull(); fun("too early catches nothing", office.doing?.item == "wait" && office.note?.contains("early") == true)
            var caught = 0, away = 0
            for turn in 0 ..< 4 {
                for _ in 0 ..< 400 where office.doing?.item != "bite" { both(1.0 / 30) }
                if turn == 0 { portrait("bite"); both(2.2); if office.doing?.item == "wait" { away += 1 } } else { office.pull(); if office.doing?.item?.hasPrefix("got") == true { caught += 1 }; both(0.6); if turn == 1 { portrait("catch") } }
            }
            fun("a bite missed gets away, one in time is caught", away == 1 && caught == 3)

            reach(.castle)
            for _ in 0 ..< 3 { office.build(); both(0.8); mate.build(); both(0.8) }
            let half = office.castle(now.timeIntervalSinceReferenceDate).level
            portrait("castle")
            fun("built together, the same on both", half >= 7 && half == mate.castle(now.timeIntervalSinceReferenceDate).level)
            for _ in 0 ..< 10 { office.build(); both(0.8) }
            fun("finished", mate.castle(now.timeIntervalSinceReferenceDate).level == OfficeActivity.castleTop)
            portrait("castle-done")
            both(OfficeActivity.castleStands - 8)
            for _ in 0 ..< 600 where office.castle(now.timeIntervalSinceReferenceDate).falling == nil { both(1.0 / 30) }
            both(0.9); portrait("castle-falls"); both(3)
            fun("then the wave takes it and it can be built again", office.castle(now.timeIntervalSinceReferenceDate).level == 0 && { office.build(); return mate.castle(now.timeIntervalSinceReferenceDate).level == 1 }())
            office.receive(OfficeSignal(kind: "set", from: id(5), record: OfficeRecord(key: "castle", n: 900, by: id(5), v: [40, 1], who: nil)))
            fun("nonsense about the castle ignored", office.castle(now.timeIntervalSinceReferenceDate).level == 1)
            both(OfficeActivity.castleFades + 2); fun("left alone, it wears away", office.castle(now.timeIntervalSinceReferenceDate).level == 0)

            reach(.skate)
            @MainActor func skater(_ s: OfficeStore, _ who: Int) -> CGPoint { s.staged(s.walkers[id(who)]!, now.timeIntervalSinceReferenceDate).position }
            let first = skater(office, 1); both(1)
            fun("skating round, in the same place on both screens", acts(office, 1) == .skate && acts(mate, 1) == .skate && skater(office, 1) == skater(mate, 1) && skater(office, 2) == skater(mate, 2) && hypot(skater(office, 1).x - first.x, skater(office, 1).y - first.y) > 8)
            fun("always on the ice", (0 ..< 6).allSatisfy { i in (0 ..< 600).allSatisfy { OfficeRink.isOn(OfficeRink.skater(i, Double($0) * 0.3).at) } })
            office.spin(); both(0.3); fun("a spin is seen by both", mate.effects[id(1)]?.item == "spin"); portrait("skate")
            office.click(CGPoint(x: 206, y: 330)); both(6); mate.stopDoing(); both(4)
            fun("a click elsewhere stops it", office.doing == nil && acts(mate, 1) == nil && acts(office, 2) == nil && hypot(office.walkers[id(1)]!.position.x - 206, office.walkers[id(1)]!.position.y - 330) < 4)

            reach(.swim)
            fun("in the water, on both screens", office.isSwimming(id(1), now.timeIntervalSinceReferenceDate) && office.isSwimming(id(2), now.timeIntervalSinceReferenceDate) && acts(mate, 1) == .swim && mate.isSwimming(id(1), now.timeIntervalSinceReferenceDate))
            office.splash(); both(0.3); fun("a splash is seen by both", mate.effects[id(1)]?.item == "splash"); portrait("swim")
            office.click(CGPoint(x: 206, y: 330)); both(8)
            fun("clicking the sand gets me out", office.doing == nil && !office.isSwimming(id(1), now.timeIntervalSinceReferenceDate) && acts(mate, 1) == nil)
            office.start(.swim); both(8); people[0].room = 1; both(9)
            fun("moving to a room ends it", office.doing == nil && acts(mate, 1) == nil)
            // Over the side of the boat
            people[0].room = 0; people[1].room = 0; both(14)
            click(office, 200, 400); click(mate, 300, 410); both(1)
            fun("fishing from the boat, on both screens", acts(office, 1) == .fish && acts(mate, 1) == .fish && acts(office, 2) == .fish && office.walkers[id(1)]?.isSeated == true)
            both(1); portrait("boat")
            office.stopDoing(); mate.stopDoing(); both(0.5)
            fun("and I stay in it afterwards", office.doing == nil && acts(mate, 1) == nil && office.walkers[id(1)].map { $0.isSeated && OfficePlan.isBoat($0.position) } == true)
            click(office, 158, 316); both(0.3); fun("the campfire does nothing from the boat", office.doing == nil)
            fun("none of round three joined a call", joins.isEmpty)
            var shoulders = 0
            do {
                people[0].room = 3; both(14)
                for to in [CGPoint(x: 40, y: 310), CGPoint(x: 544, y: 314), CGPoint(x: 206, y: 290), CGPoint(x: 358, y: 354), CGPoint(x: 60, y: 354)] {
                    office.click(to)
                    for _ in 0 ..< 240 { both(1.0 / 30); if let p = office.walkers[id(1)]?.position, !OfficePlan.isFree(p) { shoulders += 1 } }
                }
            }
            fun("I walk round the furniture, not through it (\(shoulders) frames of 1200 touching the margin)", shoulders <= 3)
            mate.doing = nil

            // One picture with everything going on.
            people[0].room = 1; people[1].room = 1; both(9)
            people[2].room = 1; people[2].drink = "mug"; people[3].react = "party"; people[4].react = "heart"; people[5].react = "laugh"
            people[6].lie = true; people[6].target = OfficePlan.spots(3)[1].point; people[6].room = 3; people[7].room = 3; people[7].drink = "coffee"; people[7].target = CGPoint(x: 206, y: 334)
            people[8].room = 3; people[8].lie = true; people[8].target = OfficePlan.bed
            office.click(CGPoint(x: 135, y: 215)); mate.click(CGPoint(x: 162, y: 215)); both(9)
            for i in [3, 4, 5] { people[i].reactN += 1 }
            office.react(.five); both(0.5)
            office.hover(CGPoint(x: l1 + 35, y: 200))
            do {
                office.hourOverride = 12
                if let image = office.picture(now: now) {
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("fun.png"))
                }
            }
            office.hover(nil)
            office.hourOverride = nil
            office.prompt = .music
            // The party on the real window (its lights aren't part of the picture).
            office.roster = { people }
            office.start(); try? await Task.sleep(for: .seconds(1.5))
            office.prompt = .music
            try? await Task.sleep(for: .seconds(0.4))
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("party.png"))
            office.stop(); office.prompt = nil
            for i in people.indices { people[i].react = nil; people[i].lie = false; people[i].drink = nil; people[i].target = nil }
            people[2].room = 1; people[6].room = 0; people[7].room = 0; people[8].room = 0
            office.roster = { people }
            office.send = { _ in }

            office.start()
            try? await Task.sleep(for: .seconds(0.3))
            people[0].room = 2; people[1].room = 1; people[3].sharing = true; people[8].room = 3
            try? await Task.sleep(for: .seconds(1.5))
            await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("office-moving.png"))

            // At four times of day.
            people[8].room = 0
            for (name, hour) in [("morning", 7.0), ("day", 12), ("sunset", 18.5), ("night", 23)] {
                office.hourOverride = hour
                try? await Task.sleep(for: .seconds(1))
                await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent("island-\(name).png"))
            }
            office.hourOverride = nil
            // For comparing with the Windows app: the island without people, at a fixed moment.
            for hour in [7, 12, 18.5, 23] as [Double] {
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
                if OfficeChristmas.isOn { OfficeChristmas.lights(m, t); OfficeChristmas.snow(m, t) }
                try? Data(bytes: m.px, count: m.width * m.height * 4).write(to: folder.appendingPathComponent("island-\(hour).rgba"))
            }
            if !demo { exit(0) }

            // The preview: rooms are pretend calls, and teammates play along.
            OfficeSounds.isOn = true
            @MainActor func enter(_ n: Int) { people[0].room = n; team.call = n == 0 ? nil : CallState(room: "preview", number: n, connected: [], isConnecting: false) }
            office.join = { enter($0) }
            office.leave = { enter(0) }
            let games = team.games
            games.myID = { id(1) }
            games.roomPeers = { [id(2), id(3)] }
            games.nameFor = { who in people.first { $0.id == who }?.name ?? "Teammate" }
            games.colorFor = { [id(1): Color.pink, id(2): .blue][$0] ?? .orange }
            games.send = { _, _ in }
            games.openWindow = {}
            enter(1)
            people[1].room = 1; people[2].room = 1; people[3].room = 1; people[4].room = 2; people[5].room = 2; people[6].room = 3; people[7].room = 3; people[8].room = 0
            for i in people.indices { people[i].drink = nil; people[i].lie = false; people[i].react = nil }
            office.play = OfficePlayState()
            office.note = nil
            office.screen = nil
            office.prompt = nil
            // Shazz sits down to four in a row when I do, and whoever I hit throws one back.
            office.send = { s in
                Task { @MainActor in
                    if s.kind == "snow", let to = s.holder {
                        try? await Task.sleep(for: .seconds(1.1))
                        office.receive(OfficeSignal(kind: "snow", from: to, holder: id(1)))
                    } else if s.record?.key.hasPrefix("four") == true {
                        try? await Task.sleep(for: .seconds(1))
                        @MainActor func tell(_ key: String, _ v: [Double], _ who: UUID?) { office.receive(OfficeSignal(kind: "set", from: id(3), record: OfficeRecord(key: key, n: (office.play.records[key]?.n ?? 0) + 1, by: id(3), v: v, who: who))) }
                        guard let mine = office.myFourSide else { return }
                        if office.fourSeat(1 - mine) == nil { tell(mine == 0 ? "fourB" : "fourA", [1], id(3)); try? await Task.sleep(for: .seconds(0.6)) }
                        let g = office.four
                        guard !g.isOver, g.turn != mine, office.fourSeat(1 - mine) == id(3) else { return }
                        func wins(_ c: Int, _ side: Int) -> Bool { var a = g; if a.turn != side { a = FourGame([Double(1 - a.starter)] + a.moves.map(Double.init)) ?? a }; return a.drop(c) && a.winner == side }
                        let open = (0 ..< FourGame.columns).filter { g.stacks[$0].count < FourGame.rows }
                        if let c = open.first(where: { wins($0, 1 - mine) }) ?? open.randomElement() { var n = g; _ = n.drop(c); tell("four", n.shared, nil) }
                    }
                }
            }
            for (room, list) in [(1, [1, 3, 2, 5]), (2, [2, 4, 1]), (3, [5, 3])] {
                office.receive(OfficeSignal(kind: "set", from: id(2), record: OfficeRecord(key: "tree\(room)", n: 1, by: id(2), v: [Double(list.count)] + (0 ..< 12).map { $0 < list.count ? Double(list[$0]) : 0 }, who: nil)))
            }
            people[2].wear = "scarf"; people[4].wear = "antlers"; people[5].wear = "crown"; people[6].wear = "muffs"; people[3].wear = "elf"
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
                if tick == 3 { // Akshat has left something on the board
                    let heart: [Int] = (0 ... 60).flatMap { i -> [Int] in
                        let a = Double(i) / 60 * 2 * Double.pi, x = 16 * pow(sin(a), 3), y = 13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a)
                        return [500 + Int(x * 12), 280 - Int(y * 12)]
                    }
                    office.receive(OfficeSignal(kind: "board", from: id(2), board: .init(room: 1, wipes: 0, lines: [.init(id: "heart", by: id(2), n: 1, c: 2, p: heart)])))
                }
                if tick % 12 == 6 { people[7].lie.toggle() }
                if tick % 7 == 2 { office.receive(OfficeSignal(kind: "snow", from: id(2), holder: id(3))) }
                // Some of them take it easy.
                func busy(_ i: Int, _ act: OfficeActivity, _ spot: Int, _ items: [String]) {
                    people[i].act = act.rawValue; people[i].target = act.spots[spot]; people[i].item = items[tick % items.count]; people[i].itemN = tick
                }
                people[7].lie = false
                busy(7, .fire, 3, ["toast"]); people[7].itemN = tick / 4; if tick % 4 == 3 { people[7].item = "eat1" }
                busy(8, .fish, 1, ["wait", "wait", "bite", "got\(tick % 8)"]); people[8].target = nil; if tick % 4 == 1 { people[8].itemN = tick - 1 }
                busy(6, .skate, 1, ["x", "x", "spin"]); people[3].drink = "popcorn"
                if tick % 6 == 0, office.castle(Date().timeIntervalSinceReferenceDate).level < 9 {
                    let r = office.play.records["castle"], t = Date().timeIntervalSinceReferenceDate
                    if t - (r?.v[1] ?? 0) > 8 { office.receive(OfficeSignal(kind: "set", from: id(8), record: OfficeRecord(key: "castle", n: (r?.n ?? 0) + 1, by: id(8), v: [Double(office.castle(t).level + 1), t], who: nil))) }
                }
            }
        }
    }

    /// `--office-festive-selftest <folder>`: four in a row, darts and the Christmas fun,
    /// between two pretend screens.
    @MainActor func runFestiveSelfTestIfAsked() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--office-festive-selftest"), i + 1 < args.count else { return }
        let folder = URL(fileURLWithPath: args[i + 1])
        Task { @MainActor in
            func check(_ what: String, _ ok: Bool) { print("FESTIVE-SELFTEST \(ok ? "ok  " : "FAIL") \(what)") }
            func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "%08X-1111-4111-8111-%012X", n &* 0x9E3779, n))! }
            OfficeSounds.isOn = false
            let office = team.games.office, mate = OfficeStore()
            var people = ["Me", "Akshat", "Shazz", "Aakriti", "Yamla", "Noor"].enumerated().map { n, name in
                OfficePerson(id: id(n + 1), name: name, shirt: [0xff5c8a, 0x4d8dff, 0xff9f43, 0xa46bf5, 0xf7d046, 0x3fb8c4][n], room: [1, 1, 1, 1, 2, 0][n])
            }
            var joins = 0, now = Date() + 1, shots: [OfficeSignal] = []
            func wire(_ s: OfficeSignal) -> OfficeSignal { try! JSONDecoder().decode(OfficeSignal.self, from: JSONEncoder().encode(s)) }
            for (s, me, other, o) in [(office, 1, 2, mate), (mate, 2, 1, office)] {
                s.savesChoices = false
                s.sayHi = {}
                s.myID = { id(me) }
                s.join = { _ in joins += 1 }; s.leave = { joins += 1 }
                s.play.petStays = CGPoint(x: 418, y: 306); s.play.onlyDog = true
                s.roster = { [unowned o] in people.map { p in
                    guard p.id == id(other) else { return p }
                    var p = p; p.target = o.myTarget; p.lie = o.myLie; p.drink = o.myDrink; p.wear = o.myWear; return p
                } }
                s.send = { [unowned o] in shots.append($0); o.receive(wire($0)) }
            }
            @MainActor func both(_ seconds: Double) { for _ in 0 ..< Int(seconds * 30) { now += 1.0 / 30; office.step(now: now); mate.step(now: now) } }
            @MainActor func click(_ s: OfficeStore, _ x: Double, _ y: Double) { s.click(CGPoint(x: x, y: y)) }
            @MainActor func picture(_ name: String, _ hour: Double = 12) {
                office.hourOverride = hour
                if let image = office.picture(now: now) { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png")) }
                office.hourOverride = nil
            }
            let l2 = Double(OfficePlan.left(2))
            both(1)

            // Four in a row: the rules first, against a slow and simple count.
            var wrong = 0, wins = 0, draws = 0
            for _ in 0 ..< 400 {
                var g = FourGame(starter: .random(in: 0 ... 1))
                while !g.isOver { _ = g.drop(.random(in: 0 ..< 7)) }
                func at(_ c: Int, _ r: Int) -> Int? { g.stacks.indices.contains(c) && g.stacks[c].indices.contains(r) ? g.stacks[c][r] : nil }
                var found: Int?
                for c in 0 ..< 7 { for r in 0 ..< 6 { for (dx, dy) in [(1, 0), (0, 1), (1, 1), (1, -1)] { if let w = at(c, r), (1 ... 3).allSatisfy({ at(c + dx * $0, r + dy * $0) == w }) { found = w } } } }
                if found != g.winner || FourGame(g.shared) != g || FourGame(g.shared + [3]) != nil { wrong += 1 }
                if g.winner == nil { draws += 1 } else { wins += 1 }
            }
            check("four: the winner is right in 400 random games (\(wins) won, \(draws) drawn, \(wrong) wrong)", wrong == 0 && wins > 0)
            var unreached = 0
            for room in 1 ... 3 {
                for to in OfficeGame.all(in: room).flatMap({ $0.spots(room) }) + OfficePlan.treeSpots(room) {
                    let end = OfficePlan.path(from: OfficePlan.ballHome(room), to: to, clear: true).last ?? .zero
                    if !OfficePlan.isFree(to) || OfficePlan.room(at: to) != room || hypot(end.x - to.x, end.y - to.y) >= 1 { unreached += 1; print("FESTIVE-SELFTEST unreached", room, to) }
                }
            }
            check("every game and tree can be reached", unreached == 0)
            people[0].room = 2; people[1].room = 2; both(11)
            click(office, l2 + 182, 200); both(0.3); click(mate, l2 + 182, 200); both(8)
            check("we both walk to the table and it opens", office.screen == .game(.four, 2) && mate.screen == .game(.four, 2) && office.myTarget != mate.myTarget)
            office.sitAtFour(); both(0.2)
            check("I sit, my teammate sees me waiting", office.myFourSide == 0 && mate.fourSeat(0) == id(1))
            office.dropFour(3); check("no moves before someone joins", office.four.moves.isEmpty)
            mate.sitAtFour(); both(0.2)
            let first = office.four.turn == 0 ? office : mate, second = first === office ? mate : office
            second.dropFour(0); check("not my turn, no move", office.four.moves.isEmpty)
            for c in [0, 1, 2] { first.dropFour(c); second.dropFour(c); both(0.4) }
            await showWindow(office, "four"); picture("four-room")
            first.dropFour(3); both(0.8)
            check("four along the bottom wins, on both screens", first.four.winner == first.myFourSide && second.four == first.four && second.four.line.count == 4)
            second.dropFour(5); check("nothing after the end", first.four.moves.count == 7)
            await showWindow(office, "four-won")
            second.newFour(); both(0.2); check("a new game, the other begins", office.four.moves.isEmpty && mate.four == office.four && office.four.turn == second.myFourSide)
            office.receive(OfficeSignal(kind: "set", from: id(3), record: OfficeRecord(key: "four", n: 900, by: id(3), v: [0, 9], who: nil)))
            office.receive(OfficeSignal(kind: "set", from: id(3), record: OfficeRecord(key: "fourA", n: 900, by: id(3), v: [1], who: nil)))
            check("nonsense ignored", office.four.moves.isEmpty && office.fourSeat(0) == id(1))
            office.screen = nil; both(0.3); check("closing it gives up my seat", mate.fourSeat(0) == nil && mate.fourSeat(1) == id(2))
            people[1].room = 1; both(0.4); check("so does leaving the room", office.fourSeat(1) == nil && mate.screen == nil)

            // Darts
            func on(_ turn: Double, _ r: Double) -> Int { let a = turn * 2 * .pi / 20; return DartsRound.score(sin(a) * r, -cos(a) * r) }
            let aims: [(turn: Double, r: Double, score: Int)] = [(0, 0.4, 20), (1, 0.8, 1), (0, 0.61, 60), (5, 0.95, 12), (10, 0.4, 3), (15, 0.61, 33), (19, 0.4, 5), (0, 0.03, 50), (7, 0.1, 25), (3, 1.05, 0)]
            let missed = aims.filter { on($0.turn, $0.r) != $0.score }
            check("darts: the scores \(missed)", missed.isEmpty)
            var misplaced = 0
            for n in 0 ..< 20 { for side in [-0.45, 0.45] where on(Double(n) + side, 0.4) != DartsRound.numbers[n] { misplaced += 1 } }
            check("darts: every number is where the board shows it", misplaced == 0)
            people[0].room = 2; both(10); click(office, l2 + 44, 33); both(8)
            check("I walk to the darts and they open", office.screen == .game(.darts, 2))
            for (x, y) in [(0.0, -0.61), (0.02, 0.0), (0.3, 0.25)] { office.throwDart(x, y); office.throwDart(x, y); both(0.7) }
            let total = office.play.darts.total
            check("three darts, not more (\(total))", office.play.darts.darts.count == 3 && total > 110 && office.play.beatDarts && mate.dartsBest?.score == total && mate.dartsBest?.name == "Me")
            office.start(); try? await Task.sleep(for: .seconds(0.1)); office.stop()
            let round = office.play.darts // the test's clock runs ahead of the window's
            office.play.darts.darts = round.darts.map { .init(x: $0.x, y: $0.y, at: 0) }
            await showWindow(office, "darts"); picture("darts-room"); office.play.darts = round
            both(2); office.throwDart(0, 0); check("a click clears the board", office.play.darts.darts.isEmpty)
            check("a lower score doesn't replace it", !office.keepBest("darts", 20) && office.dartsBest?.score == total)
            office.receive(OfficeSignal(kind: "set", from: id(3), record: OfficeRecord(key: "darts", n: 181, by: id(3), v: [181], who: id(3)))); check("nor one nobody can get", office.dartsBest?.score == total)
            office.screen = nil

            // The tree and the gift
            for room in 1 ... 3 {
                people[0].room = room; people[1].room = room; both(11)
                let at = OfficePlan.tree(room)
                click(office, Double(at.x) + 12, Double(at.y) + 20); both(8)
                check("I walk to Room \(room)'s tree and it asks", office.prompt == .tree(room))
                for n in 0 ..< (room == 1 ? 14 : 5) { office.hang(OfficeOrnament.allCases[n % 5]) }
            }
            check("everyone sees the ornaments; a full tree makes room", mate.ornaments(1).compactMap { $0 }.count == 12 && mate.ornaments(1) == office.ornaments(1) && mate.ornaments(2).compactMap { $0 }.count == 5 && mate.ornaments(1)[0] == .cane && mate.ornaments(1)[1] == .bell)
            office.receive(OfficeSignal(kind: "set", from: id(3), record: OfficeRecord(key: "tree1", n: 900, by: id(3), v: [3] + [Double](repeating: 9, count: 12), who: nil)))
            check("made-up ornaments ignored", office.ornaments(1).compactMap { $0 }.count == 12)
            office.play.random = { 0.1 }
            office.openGift(); both(0.3)
            check("a gift, seen by my teammate", office.myWear == "scarf" && mate.walkers[id(1)]?.person.wear == "scarf")
            office.play.random = { 0.9 }; office.openGift(); check("only one a day", office.myGift?.kind == .scarf)
            office.wearGift(false); both(0.1); check("I can take it off", mate.walkers[id(1)]?.person.wear == nil)
            office.play.gift?.day -= 1; check("tomorrow there's another", office.myGift == nil && { office.openGift(); return office.myWear == "cookie" }())
            both(OfficeGift.cookieSeconds + 1); check("a cookie gets eaten", office.myWear == nil)
            await showWindow(office, "tree")

            // Snowballs, on the snow.
            for i in people.indices { people[i].room = 3 }
            office.prompt = nil; both(14); joins = 0
            click(office, 206, 330); click(mate, 120, 300); both(7); shots = []
            let him = office.walkers[id(2)]!.position
            check("pointing at a teammate offers a snowball", office.thing(at: CGPoint(x: him.x, y: him.y - 12)) == .snowball(id(2)))
            click(office, him.x, him.y - 12); click(office, him.x, him.y - 12); both(0.25); picture("snowball")
            check("one at a time, flying on both screens", shots.count == 1 && office.play.snow.count == 1 && mate.play.snow.count == 1)
            both(0.5); picture("snowball-hit")
            check("it lands, and they are told", mate.play.snowedOn[id(2)] != nil && mate.note?.contains("snowball") == true && office.myTarget != nil && office.walkers[id(1)]!.isWalking == false)
            for _ in 0 ..< 30 { office.receive(OfficeSignal(kind: "snow", from: id(3), holder: id(1))) }
            check("a flood is held back", office.play.snow.filter { $0.from == id(3) }.count == 1)
            both(9); check("then the snow is gone", office.play.snow.isEmpty && office.play.snowedOn.isEmpty)
            people[2].room = 1; both(8); office.receive(OfficeSignal(kind: "snow", from: id(3), holder: id(1))); check("not from another room", office.play.snow.isEmpty)
            check("a teammate in another room isn't a target: clicking there still joins", { let p = office.walkers[id(3)]!.position; return office.thing(at: CGPoint(x: p.x, y: p.y - 12)) != .snowball(id(3)) }())
            check("nothing here joined or left a call", joins == 0)

            // Every gift, from every side, and the beach at four times of day.
            for (i, gift) in OfficeGift.allCases.enumerated() { people[i].room = 3; people[i].wear = gift.rawValue; people[i].target = CGPoint(x: 60 + Double(i) * 26, y: 302) }
            office.roster = { people }; office.myID = { nil }; both(10); picture("gifts")
            for i in people.indices { people[i].target!.x += i % 2 == 0 ? 12 : -12 }; both(0.15); picture("gifts-walking")
            for i in people.indices { people[i].target!.y = 262 }; both(0.3); picture("gifts-back")
            both(5)
            for (name, hour) in [("morning", 7.0), ("day", 12), ("sunset", 18.5), ("night", 23)] {
                office.hourOverride = hour
                await showWindow(office, "snow-" + name)
            }
            exit(0)

            @MainActor func showWindow(_ office: OfficeStore, _ name: String) async {
                let was = (office.roster, office.send)
                OfficeWindow.shared.show(office, team: team, activate: false)
                try? await Task.sleep(for: .seconds(0.9))
                await snap(OfficeWindow.shared.nsWindow, to: folder.appendingPathComponent(name + ".png"))
                office.stop()
                (office.roster, office.send) = was
                now = max(now, Date())
            }
        }
    }

    /// `--board-selftest <folder>`: lines must show on the open close-up as they're drawn, mine
    /// and a teammate's, with nothing else changing.
    @MainActor func runBoardSelfTestIfAsked() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--board-selftest"), i + 1 < args.count else { return }
        let folder = URL(fileURLWithPath: args[i + 1])
        Task { @MainActor in
            let office = team.games.office, me = UUID(), mate = UUID()
            OfficeSounds.isOn = false
            office.savesChoices = false
            office.sayHi = {}; office.send = { _ in }; office.join = { _ in }; office.leave = {}
            office.myID = { me }
            office.roster = { [OfficePerson(id: me, name: "Me", shirt: 0xff5c8a, room: 1)] }
            OfficeWindow.shared.show(office, team: team, activate: false)
            try? await Task.sleep(for: .seconds(1.5))
            office.screen = .board(1)
            try? await Task.sleep(for: .seconds(1.5))
            /// How much of the board (dark, in the middle of the window) is drawn on.
            @MainActor func ink(_ name: String) async -> Int {
                let url = folder.appendingPathComponent(name + ".png")
                await snap(OfficeWindow.shared.nsWindow, to: url)
                guard let data = try? Data(contentsOf: url), let rep = NSBitmapImageRep(data: data) else { return -1 }
                let w = Double(rep.pixelsWide), h = Double(rep.pixelsHigh)
                var n = 0
                for y in stride(from: Int(h * 0.2), to: Int(h * 0.68), by: 3) { for x in stride(from: Int(w * 0.12), to: Int(w * 0.88), by: 3) {
                    if let c = rep.colorAt(x: x, y: y), c.greenComponent > 0.45 { n += 1 }
                } }
                return n
            }
            let was = await ink("board-0")
            for x in stride(from: 100, through: 900, by: 20) { office.draw(1, x, 150, colour: 3) }
            try? await Task.sleep(for: .seconds(0.3))
            let mine = await ink("board-1-mine")
            print("BOARD-SELFTEST \(was == 0 && mine > 200 ? "ok  " : "FAIL") my line shows while I'm still drawing it (\(was) to \(mine))")
            office.endLine()
            office.receive(OfficeSignal(kind: "board", from: mate, board: .init(room: 1, wipes: 0, lines: [.init(id: "m", by: mate, n: 9, c: 4, p: [100, 400, 900, 400])])))
            try? await Task.sleep(for: .seconds(0.3))
            let theirs = await ink("board-2-theirs")
            print("BOARD-SELFTEST \(theirs > mine + 200 ? "ok  " : "FAIL") so does a teammate's (\(mine) to \(theirs))")
            exit(0)
        }
    }

    /// `--update-selftest <feed address> <folder>`: updates from a pretend release as the button
    /// does. With "panel" as the address it checks going back to the room, and saves pictures
    /// of the panel with nobody and somebody in the rooms.
    @MainActor func runUpdateSelfTestIfAsked() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--update-selftest"), i + 2 < args.count else { return }
        let folder = URL(fileURLWithPath: args[i + 2])
        setvbuf(stdout, nil, _IONBF, 0)
        @MainActor func check(_ ok: Bool, _ what: String) { print("UPDATE-SELFTEST \(ok ? "ok  " : "FAIL") \(what)") }
        guard args[i + 1] == "panel" else {
            updater.feed = URL(string: args[i + 1])!
            updater.onMessage = { print("UPDATE-SELFTEST says: \($0)") }
            Task { @MainActor in
                await updater.updateNow()
                print("UPDATE-SELFTEST still running \(Updater.currentVersion), available: \(updater.available?.version ?? "none"), busy: \(updater.isBusy || updater.isWorking)")
                exit(0)
            }
            return
        }
        AfterUpdate(room: 2, isMuted: true).save()
        let back = AfterUpdate.take()
        check(back?.room == 2 && back?.isMuted == true, "the room and mute setting come back")
        check(AfterUpdate.take() == nil, "only once")
        AfterUpdate(room: 2, isMuted: false, at: Date() - 600).save()
        check(AfterUpdate.take() == nil, "not when the app is opened much later")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            await team.prepareForUpdate()
            check(AfterUpdate.take()?.room == nil, "in no room, there's no room to go back to")
            showPopover()
            try? await Task.sleep(for: .seconds(1.5))
            let panel = popover.contentViewController?.view.window
            await snap(panel, to: folder.appendingPathComponent("panel-empty.png"))
            updater.pretend(version: "9.9.9")
            let others = Array(team.teammates.prefix(3)).map(\.id)
            team.call = CallState(room: "selftest", number: 1, connected: Set(others), isConnecting: false)
            try? await Task.sleep(for: .seconds(1.5))
            await snap(panel, to: folder.appendingPathComponent("panel-busy.png"))
            team.call = nil
            exit(0)
        }
    }

    private func snap(_ window: NSWindow?, to url: URL) async {
        guard let window, let content = try? await SCShareableContent.current,
              let sc = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { print("GAMES-SELFTEST no snapshot for \(url.lastPathComponent)"); return }
        let config = SCStreamConfiguration()
        config.width = Int(sc.frame.width) * 2
        config.height = Int(sc.frame.height) * 2
        config.showsCursor = false
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: sc), configuration: config) else {
            // The screen is locked: the window draws itself instead.
            guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            return
        }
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
