import Cocoa
import WebKit

/// Window size at scale 1, in points: the crop of the web scene's frame set in web/core.js
/// (`CROP`). At scale 1 the cat is drawn at the size it has on the reference web page.
let designSize = CGSize(width: 360, height: 368)

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// The main cat first; a second one joins when 第二只猫 is on.
    var cats: [CatPanel] = []
    var main: CatPanel { cats[0] }
    var panel: NSPanel { main.panel }
    var statusItem: NSStatusItem!
    /// Pause high-frequency WebView cursor forwarding while AppKit tracks menu navigation.
    var isTrackingMenu = false
    var menuTrackingDepth = 0
    var menuNeedsRefresh = true
    var menuTickTimer: Timer?
    var tapRetry: Timer?
    var statusTimer: Timer?
    var eventTap: CFMachPort?
    var keyboardAllowed = true
    var pendingDelta = CGPoint.zero
    var heldModifiers = Set<Int>()
    /// Keys the page thinks are down, with when they went down (see releaseLostKeys).
    var heldKeys: [Int: Date] = [:]
    var heldCheck: Timer?
    /// Count only, for status.txt; which keys were pressed is never kept.
    var keyEvents = 0
    /// Not remembered across restarts: a pomodoro started yesterday is over.
    var pomodoro = false
    /// Off in the check modes, which must not overwrite the real app's status.txt.
    var statusReports = true
    let defaults = UserDefaults.standard
    lazy var settings = SettingsWindow(app: self)
    lazy var stats = StatsWindow(app: self)
    lazy var updater = Updater(app: self)
    /// The MCP server for the AI coding companion; forwards `set_agent_status` to every cat.
    lazy var mcp = MCPServer { [weak self] status, text, ttl in
        guard let self else { return }
        let args = [status, text ?? "", String(ttl ?? 8000)].map(Self.jsString).joined(separator: ",")
        self.js("cat.agentEvent(\(args)); 1")
    }
    /// A JS string literal for arbitrary text (JSON-encode and escape what JSON leaves raw).
    static func jsString(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        var json = String(decoding: data, as: UTF8.self)
        json = String(json.dropFirst().dropLast())  // the array brackets
        // JSON is valid JS except for the line separators, which JSON.stringify leaves literal.
        json = json.replacingOccurrences(of: "\u{2028}", with: "\\u2028")
        json = json.replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        return json
    }

    var scale: CGFloat {
        get { CGFloat(defaults.object(forKey: "catScale") as? Double ?? 0.9) }
        set { defaults.set(Double(newValue), forKey: "catScale") }
    }
    var coat: String {
        get { defaults.string(forKey: "coat") ?? "black" }
        set { defaults.set(newValue, forKey: "coat") }
    }
    /// The second cat's coat; it shares the rest of the look with the main cat.
    var coat2: String {
        get { defaults.string(forKey: "cat2.coat") ?? "orange" }
        set { defaults.set(newValue, forKey: "cat2.coat") }
    }
    /// "2d" (flat, the default) or "3d" (soft shading).
    var style: String {
        get { defaults.string(forKey: "style") ?? "2d" }
        set { defaults.set(newValue, forKey: "style") }
    }
    /// Stripes are remembered per coat: "auto" lets the page pick (orange is a tabby, grey is plain).
    var pattern: String {
        get { defaults.string(forKey: "pattern.\(coat)") ?? "auto" }
        set { defaults.set(newValue, forKey: "pattern.\(coat)") }
    }
    var eyeColor: String {
        get { defaults.string(forKey: "eyeColor") ?? "auto" }
        set { defaults.set(newValue, forKey: "eyeColor") }
    }
    var eyeShine: String {
        get { defaults.string(forKey: "eyeShine") ?? "classic" }
        set { defaults.set(newValue, forKey: "eyeShine") }
    }
    var blush: Bool {
        get { defaults.bool(forKey: "blush") }
        set { defaults.set(newValue, forKey: "blush") }
    }
    var whiskers: Bool {
        get { defaults.object(forKey: "whiskers") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "whiskers") }
    }
    var collar: String {
        get { defaults.string(forKey: "collar") ?? "none" }
        set { defaults.set(newValue, forKey: "collar") }
    }
    /// Colourpoint coats fade into their points, as in 1.0.4, instead of a crisp edge.
    var softPoints: Bool {
        get { defaults.object(forKey: "softPoints") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "softPoints") }
    }
    var gloves: String {
        get { defaults.string(forKey: "gloves") ?? "auto" }
        set { defaults.set(newValue, forKey: "gloves") }
    }
    var mouseCable: Bool {
        get { defaults.object(forKey: "mouseCable") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "mouseCable") }
    }
    var keyboardColor: String {
        get { defaults.string(forKey: "keyboardColor") ?? "cream" }
        set { defaults.set(newValue, forKey: "keyboardColor") }
    }
    /// How see-through the whole picture is, 1 solid.
    var opacity: Double {
        get { defaults.object(forKey: "opacity") as? Double ?? 1 }
        set { defaults.set(newValue, forKey: "opacity") }
    }
    /// Behaviour settings from the 调节 window, only those changed from the defaults in web/tuning.js.
    var tune: [String: Any] {
        get { defaults.dictionary(forKey: "tune") ?? [:] }
        set { defaults.set(newValue, forKey: "tune") }
    }
    var privacy: Bool {
        get { defaults.bool(forKey: "privacy") }
        set { defaults.set(newValue, forKey: "privacy") }
    }
    /// Clicks always pass through to the window underneath; the menu is then reached from the menu bar.
    var clickThrough: Bool {
        get { defaults.bool(forKey: "clickThrough") }
        set {
            defaults.set(newValue, forKey: "clickThrough")
            for cat in cats { cat.updateMouseTarget() }
        }
    }
    var sleepAfter: Int {
        get { defaults.object(forKey: "sleepAfter") as? Int ?? 60 }
        set { defaults.set(newValue, forKey: "sleepAfter") }
    }
    /// The purr; off unless asked for.
    var sound: Bool {
        get { defaults.bool(forKey: "sound") }
        set { defaults.set(newValue, forKey: "sound") }
    }
    /// Holiday hats and scarf, and the winter fluff.
    var festival: Bool {
        get { defaults.object(forKey: "festival") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "festival") }
    }
    /// The mug on the desk that the cat now and then pushes off.
    var cup: Bool {
        get { defaults.object(forKey: "cup") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "cup") }
    }
    var secondCat: Bool {
        get { defaults.bool(forKey: "secondCat") }
        set { defaults.set(newValue, forKey: "secondCat") }
    }
    /// "play": both cats have a keyboard and mouse; "split": the main cat types, the second works the mouse.
    var pairMode: String {
        get { defaults.string(forKey: "pairMode") ?? "play" }
        set { defaults.set(newValue, forKey: "pairMode") }
    }

    /// One-time move from the old KeyCat data folder to ZCat, then drop the old copy.
    /// Runs before anything reads settings, so the migrated values are what this launch sees.
    private func migrateLegacyDataIfNeeded() {
        let fm = FileManager.default
        // Carry old UserDefaults over to the new bundle identifier's domain before it is read.
        let oldDomain = "com.local.keycat"
        let newDomain = Bundle.main.bundleIdentifier ?? "com.zz555z.zcat"
        let marker = UserDefaults.standard.bool(forKey: "didMigrateFromKeyCat")
        if !marker, oldDomain != newDomain, let oldValues = UserDefaults.standard.persistentDomain(forName: oldDomain) {
            let fresh = UserDefaults.standard.persistentDomain(forName: newDomain) ?? [:]
            for (key, value) in oldValues where fresh[key] == nil {
                UserDefaults.standard.set(value, forKey: key)
            }
            UserDefaults.standard.set(true, forKey: "didMigrateFromKeyCat")
            UserDefaults.standard.removePersistentDomain(forName: oldDomain)
            log("migrated UserDefaults \(oldDomain) -> \(newDomain)")
        }

        let os = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
        guard let base = os else { return }
        let oldDir = base.appendingPathComponent("KeyCat")
        let newDir = base.appendingPathComponent("ZCat")
        let oldPictures = fm.urls(for: .picturesDirectory, in: .userDomainMask).first?.appendingPathComponent("KeyCat")
        let newPictures = fm.urls(for: .picturesDirectory, in: .userDomainMask).first?.appendingPathComponent("ZCat")

        if fm.fileExists(atPath: oldDir.path) {
            if !fm.fileExists(atPath: newDir.path) {
                try? fm.moveItem(at: oldDir, to: newDir)
                log("migrated data folder KeyCat -> ZCat")
            } else {
                // New folder already exists: carry over only files the new one does not have.
                if let items = try? fm.contentsOfDirectory(at: oldDir, includingPropertiesForKeys: nil) {
                    for item in items {
                        let dest = newDir.appendingPathComponent(item.lastPathComponent)
                        if !fm.fileExists(atPath: dest.path) { try? fm.moveItem(at: item, to: dest) }
                    }
                }
                try? fm.removeItem(at: oldDir)
                log("merged legacy KeyCat data into ZCat")
            }
        }

        if let oldPictures, let newPictures, fm.fileExists(atPath: oldPictures.path) {
            try? fm.createDirectory(at: newPictures, withIntermediateDirectories: true)
            if let items = try? fm.contentsOfDirectory(at: oldPictures, includingPropertiesForKeys: nil) {
                for item in items {
                    let dest = newPictures.appendingPathComponent(item.lastPathComponent)
                    if !fm.fileExists(atPath: dest.path) { try? fm.moveItem(at: item, to: dest) }
                }
            }
            try? fm.removeItem(at: oldPictures)
            log("migrated pictures KeyCat -> ZCat")
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        migrateLegacyDataIfNeeded()
        cats = [CatPanel(app: self, index: 0)]
        applyScale(scale, keepOrigin: false)
        panel.orderFrontRegardless()
        if secondCat { setSecondCat(true) }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setStatusIcon(warning: !keyboardAllowed)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        installMouseMonitors()
        startKeyboardTap()
        let check = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.releaseLostKeys() }
        }
        RunLoop.main.add(check, forMode: .common)
        heldCheck = check
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        menuTickTimer = t
        mcp.startHTTP()
        // Online update checks are disabled for this customized build; updater implementation remains available.
    }

    func applicationWillTerminate(_ notification: Notification) {
        updater.install()
    }

    /// Adds or removes the second cat, next to the main one.
    func setSecondCat(_ on: Bool) {
        secondCat = on
        if on, cats.count == 1 {
            let cat = CatPanel(app: self, index: 1)
            cats.append(cat)
            let size = panel.frame.size
            let origin = savedOrigin(for: cat) ?? CGPoint(x: panel.frame.minX - size.width * 0.72, y: panel.frame.minY)
            cat.panel.setFrame(CGRect(origin: origin, size: size), display: true)
            if panel.isVisible { cat.panel.orderFrontRegardless() }
        } else if !on, cats.count > 1 {
            let cat = cats.removeLast()
            cat.panel.orderOut(nil)
            cat.webView.configuration.userContentController.removeScriptMessageHandler(forName: "cat")
            main.js("cat.friend(null)")
        }
        pushOptions()
        refreshMenus()
    }

    func pageLoaded(_ cat: CatPanel) {
        // The main cat keeps the memory; hand it over before anything else happens.
        if cat.isMain { cat.js("cat.memory(\(memoryJSON))") }
        pushOptions(to: cat)
        cat.lastFriend = nil
        guard cat.isMain, statusReports else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.reportStatus() }
        statusTimer?.invalidate()
        statusTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reportStatus() }
        }
    }

    /// ~/Library/Application Support/ZCat/<name>, creating the folder if needed.
    func supportFile(_ name: String) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZCat")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(name)
    }

    /// Appends to log.txt in the support folder (lifecycle only, never input).
    func log(_ text: String) {
        let url = supportFile("log.txt")
        let line = "\(Date()) \(text)\n".data(using: .utf8)!
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            try? line.write(to: url)
        }
    }

    /// What the cat remembers (web/life.js), kept as the JSON the page posted.
    var memoryJSON: String {
        guard let data = defaults.data(forKey: "memory"), let text = String(data: data, encoding: .utf8) else { return "null" }
        return text
    }

    func options(for cat: CatPanel) -> [String: Any] {
        let role = secondCat && pairMode == "split" ? (cat.isMain ? "keys" : "mouse") : "both"
        return ["style": style, "scale": scale, "coat": cat.isMain ? coat : coat2, "pattern": cat.isMain ? pattern : "auto",
                "eye": eyeColor, "shine": eyeShine, "blush": blush, "whiskers": whiskers, "collar": collar,
                "softPoints": softPoints, "gloves": gloves, "cable": mouseCable, "board": keyboardColor, "opacity": opacity,
                "privacy": privacy, "sleepAfter": sleepAfter > 0 ? sleepAfter : 1e9, "tune": tune,
                "sound": sound, "festival": festival, "cup": cup, "pomodoro": cat.isMain && pomodoro,
                "role": role, "persist": cat.isMain]
    }

    func pushOptions() {
        for cat in cats { pushOptions(to: cat) }
    }

    func pushOptions(to cat: CatPanel) {
        guard let data = try? JSONSerialization.data(withJSONObject: options(for: cat)),
              let json = String(data: data, encoding: .utf8) else { return }
        cat.js("cat.options(\(json))")
    }

    /// Input and anything else every cat should hear.
    func js(_ script: String) {
        for cat in cats { cat.js(script) }
    }

    // MARK: Frame loop: forward the pointer to the page.

    func tick() {
        guard !isTrackingMenu else { return }
        let screen = NSEvent.mouseLocation
        let delta = pendingDelta
        pendingDelta = .zero
        for cat in cats {
            let page = cat.pagePoint(screen: screen)
            var calls: [String] = []
            if page != cat.lastCursor {
                cat.lastCursor = page
                calls.append("cat.cursor(\(Int(page.x)),\(Int(page.y)))")
            }
            if delta != .zero { calls.append(String(format: "cat.mouseMove(%.1f,%.1f)", delta.x, delta.y)) }
            // Each cat knows where the other one's head is, to look at it and play.
            if cats.count > 1 {
                let other = cats[1 - cat.index]
                let at = cat.pagePoint(screen: other.headOnScreen)
                if cat.lastFriend.map({ abs($0.x - at.x) + abs($0.y - at.y) > 2 }) ?? true {
                    cat.lastFriend = at
                    calls.append("cat.friend(\(Int(at.x)),\(Int(at.y)))")
                }
            }
            if !calls.isEmpty {
                let script = calls.joined(separator: ";")
                cat.js(script)
            }
            if cat.hit != "none" && !cat.dragging { refreshCursor(cat) }
        }
    }

    /// Messages from a cat's page: what is under the pointer, the memory to keep, a file to save,
    /// a picture for the 今日小结 card, something to pass on to the other cat.
    func catMessage(_ cat: CatPanel, _ body: [String: Any]) {
        if let value = body["hit"] as? String {
            cat.hit = value
            cat.updateMouseTarget()
            refreshCursor(cat)
        } else if cat.isMain, let memory = body["memory"] as? [String: Any] {
            if let data = try? JSONSerialization.data(withJSONObject: memory) { defaults.set(data, forKey: "memory") }
            stats.memoryChanged()
        } else if let file = body["saveFile"] as? [String: Any], let name = file["name"] as? String,
                  let base64 = file["base64"] as? String {
            saveToPictures(name: name, base64: base64)
        } else if let portrait = body["portrait"] as? String {
            stats.showPortrait(portrait)
        } else if let event = body["friend"] as? String, ["swat", "blink"].contains(event), cats.count > 1 {
            cats[1 - cat.index].js("cat.friendEvent('\(event)')")
        }
    }

    /// Saves a picture the page made into ~/Pictures/ZCat and shows it in Finder.
    func saveToPictures(name: String, base64: String) {
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        guard ["gif", "png"].contains((safe as NSString).pathExtension.lowercased()), !safe.hasPrefix("."),
              let data = Data(base64Encoded: base64) else { return }
        let dir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0].appendingPathComponent("ZCat")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(safe)
            try data.write(to: url)
            NSWorkspace.shared.activateFileViewerSelecting([url])
            log("saved \(safe)")
        } catch {
            log("saving \(safe) failed: \(error.localizedDescription)")
        }
    }

    func refreshCursor(_ cat: CatPanel) {
        guard cat.hit != "none", !clickThrough else { return }
        (cat.dragging ? NSCursor.closedHand : NSCursor.openHand).set()
    }

    func pet(_ cat: CatPanel, down: Bool, x: CGFloat) {
        let script = "cat.pet(\(down), \(Int(x)))"
        cat.js(script)
    }

    // MARK: Input

    func installMouseMonitors() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] event in
            MainActor.assumeIsolated { self?.addDelta(event) }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            MainActor.assumeIsolated { self?.addDelta(event) }
            return event
        }
        NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel]) { [weak self] event in
            MainActor.assumeIsolated { self?.pendingDelta.y += -event.scrollingDeltaY * 0.4 }
        }
        let buttons: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp]
        NSEvent.addGlobalMonitorForEvents(matching: buttons) { [weak self] event in
            MainActor.assumeIsolated {
                let down = event.type == .leftMouseDown || event.type == .rightMouseDown
                let button = (event.type == .rightMouseDown || event.type == .rightMouseUp) ? "right" : "left"
                guard let self else { return }
                self.js("cat.mouseButton('\(button)',\(down))")
            }
        }
    }

    func addDelta(_ event: NSEvent) {
        guard !isTrackingMenu else { return }
        pendingDelta.x += event.deltaX
        pendingDelta.y += event.deltaY
    }

    /// Only which key went down or up reaches the page; nothing typed is stored or logged.
    func handleKey(_ keyCode: Int, down: Bool) {
        keyEvents += 1
        // Caps lock sends no key-up; the page lets it spring back by itself.
        if keyCode != 57 { heldKeys[keyCode] = down ? Date() : nil }
        guard let code = KeyMap.code(keyCode) else { return }
        js("cat.key('\(code)',\(down))")
    }

    /// The tap never sees some key-ups: locking the screen (⌃⌘Q), a password field's secure input,
    /// or the tap being switched off for a moment. The key would then stay down on the page and its
    /// label hang over the keyboard until pressed again. So a key held for a while is checked
    /// against the keyboard itself, and let go if it is not actually down.
    func releaseLostKeys() {
        let now = Date()
        for (keyCode, since) in heldKeys where now.timeIntervalSince(since) > 0.4 {
            if CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(keyCode)) { continue }
            heldModifiers.remove(keyCode)
            handleKey(keyCode, down: false)
        }
    }

    /// A listen-only tap can be created without Input Monitoring and then never fire,
    /// so the permission itself decides whether the keyboard counts as working.
    func startKeyboardTap() {
        if CGPreflightListenEventAccess(), createTap() {
            keyboardAllowed = true
            return
        }
        keyboardAllowed = false
        CGRequestListenEventAccess()
        updateStatusTitle()
        // Give the system prompt a moment; if access is still missing, say what to do.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, !self.keyboardAllowed else { return }
            self.explainPermission()
        }
        tapRetry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, CGPreflightListenEventAccess(), self.createTap() else { return }
                self.keyboardAllowed = true
                self.updateStatusTitle()
                timer.invalidate()
                self.reportStatus()
            }
        }
    }

    func explainPermission() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "ZCat 需要「输入监控」权限才能跟着你敲键盘"
        alert.informativeText = "请在「系统设置 › 隐私与安全性 › 输入监控」里打开 ZCat。"
            + "如果列表里已有 ZCat 但打开后仍没反应，先用「−」删掉它，再重新打开 ZCat 授权。"
            + "ZCat 只用按键位置驱动动画，不记录你输入的内容。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn { openPrivacy() }
    }

    func updateStatusTitle() {
        setStatusIcon(warning: !keyboardAllowed)
    }

    /// Use the supplied white cat artwork directly in the macOS menu bar.
    private func setStatusIcon(warning: Bool) {
        guard let button = statusItem?.button,
              let url = Bundle.main.resourceURL?.appendingPathComponent("ZCatMenu.png"),
              let source = NSImage(contentsOf: url) else { return }
        let templateSource = source.copy() as! NSImage
        templateSource.size = NSSize(width: 18, height: 18)
        source.size = NSSize(width: 18, height: 18)
        if warning {
            let composite = NSImage(size: NSSize(width: 32, height: 18))
            composite.lockFocus()
            templateSource.draw(in: NSRect(x: 0, y: 0, width: 18, height: 18))
            let symbol = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "需要输入监控权限")
            symbol?.isTemplate = true
            symbol?.draw(in: NSRect(x: 19, y: 4, width: 12, height: 12))
            composite.unlockFocus()
            button.image = composite
        } else {
            button.image = templateSource
        }
        button.imagePosition = .imageOnly
        button.title = ""
        button.toolTip = warning ? "ZCat：需要输入监控权限" : "ZCat"
    }

    /// Troubleshooting line in ~/Library/Application Support/ZCat/status.txt:
    /// keyboard permission and how many animation frames the page drew in the last second.
    func reportStatus() {
        main.js("cat.state.ticks = 0; 1")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            self.main.webView.evaluateJavaScript("cat.state.ticks") { result, _ in
                let fps = (result as? NSNumber).map { "\($0.intValue)" } ?? "?"
                let access = CGPreflightListenEventAccess() ? "granted" : "missing"
                let line = "\(Date()) keyboard=\(self.keyboardAllowed ? "active" : "waiting for permission") "
                    + "inputMonitoring=\(access) keyEvents=\(self.keyEvents) fps=\(fps)\n"
                try? line.write(to: self.supportFile("status.txt"), atomically: true, encoding: .utf8)
            }
        }
    }

    func createTap() -> Bool {
        guard eventTap == nil else { return true }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                          eventsOfInterest: CGEventMask(mask), callback: keyTapCallback, userInfo: refcon)
        else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        return true
    }

    func handleFlags(_ keyCode: Int, _ flags: CGEventFlags) {
        if keyCode == 57 {
            handleKey(keyCode, down: true)
            return
        }
        let flag: CGEventFlags
        switch keyCode {
        case 56, 60: flag = .maskShift
        case 59, 62: flag = .maskControl
        case 58, 61: flag = .maskAlternate
        case 54, 55: flag = .maskCommand
        case 63: flag = .maskSecondaryFn
        default: return
        }
        // flagsChanged names the key that toggled; with its family flag cleared it was released.
        let isDown = flags.contains(flag) && !heldModifiers.contains(keyCode)
        if isDown { heldModifiers.insert(keyCode) } else { heldModifiers.remove(keyCode) }
        handleKey(keyCode, down: isDown)
    }
}

private let keyTapCallback: CGEventTapCallBack = { _, type, event, refcon in
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let app = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()
    MainActor.assumeIsolated {
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap = app.eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .keyDown:
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { app.handleKey(keyCode, down: true) }
        case .keyUp:
            app.handleKey(keyCode, down: false)
        case .flagsChanged:
            app.handleFlags(keyCode, event.flags)
        default:
            break
        }
    }
    return Unmanaged.passUnretained(event)
}
