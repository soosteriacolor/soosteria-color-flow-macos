import Cocoa
import WebKit
import UniformTypeIdentifiers

// =============================================================================
// SOOSTERIA Color Flow 1.0 — Native macOS AppKit + WKWebView Studio Host
// Автор проекта и арт-дирекшн: Николай Безгин · www.soosteria.pro
// =============================================================================

private let kBundleId = "pro.soosteria.colorflow"
private let kOpenSettingsNotification = NSNotification.Name("pro.soosteria.colorflow.openSettings")
private let kLaunchAgentLabel = "pro.soosteria.colorflow"

private let kPresets: [(id: String, title: String)] = [
    ("signature",  "SOOSTERIA Signature"),
    ("setaprint",  "Setaprint 1:1"),
    ("cyber",      "Кибер-неон"),
    ("apple_mesh", "Apple Mesh"),
    ("gold",       "Жидкое золото"),
    ("ocean",      "Глубокий океан"),
    ("swiss",      "Swiss Grid"),
    ("zen",        "Дзен-поле")
]

// Weak wrapper to prevent WKUserContentController retain cycles
final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

// Helper to safely pass raw JSON text into WKWebView JS handler
private func sendJsonToWebView(_ webView: WKWebView?, ready: Bool, json: String) {
    guard ready, let wv = webView else { return }
    // Escape U+2028 / U+2029 line separators if present inside JSON strings
    let safeJson = json
        .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
        .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    let js = "if (window.__soosteriaReceive) { window.__soosteriaReceive(\(safeJson)); }"
    wv.evaluateJavaScript(js, completionHandler: nil)
}

// =============================================================================
// ОКНО 1: ЖИВЫЕ ОБОИ (СТРОГО ПОЗАДИ ЯРЛЫКОВ РАБОЧЕГО СТОЛА MACOS)
// =============================================================================
final class WallpaperWindowController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let window: NSWindow
    let webView: WKWebView
    private var webReady = false
    private var orbNorm: CGRect = .zero

    var onTelemetry: ((String) -> Void)?
    var onActivePreset: ((String?) -> Void)?
    var onSavePng: ((String) -> Void)?
    var onReady: (() -> Void)?

    init(processPool: WKProcessPool) {
        let screenFrame = NSScreen.screens.first?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        window = NSWindow(
            contentRect: screenFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // +1 above kCGDesktopWindowLevel places it above static macOS wallpaper and strictly behind Finder icons!
        let desktopLevel = Int(CGWindowLevelForKey(.desktopWindow)) + 1
        window.level = NSWindow.Level(rawValue: desktopLevel)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.isOpaque = true
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(srgbRed: 7.0 / 255.0, green: 7.0 / 255.0, blue: 12.0 / 255.0, alpha: 1.0)

        let config = WKWebViewConfiguration()
        config.processPool = processPool
        config.websiteDataStore = .default()
        let roleScript = WKUserScript(
            source: "window.__SOOSTERIA_HOST_ROLE__ = 'wallpaper'; window.__SOOSTERIA_PLATFORM__ = 'macos';",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(roleScript)

        webView = WKWebView(frame: NSRect(origin: .zero, size: screenFrame.size), configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.setValue(false, forKey: "drawsBackground")

        super.init()

        config.userContentController.add(WeakScriptHandler(self), name: "soosteria")
        webView.navigationDelegate = self
        window.contentView = webView
        loadContent()
    }

    private func loadContent() {
        guard let url = Bundle.main.url(forResource: "wallpaper", withExtension: "html") else {
            return
        }
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    func showAndDock() {
        updateScreenBounds()
        window.orderBack(nil)
    }

    func updateScreenBounds() {
        guard let screen = NSScreen.screens.first else { return }
        window.setFrame(screen.frame, display: true)
    }

    func sendJson(_ json: String) {
        sendJsonToWebView(webView, ready: webReady, json: json)
    }

    func hitTestOrbNorm(nx: Double, nyTop: Double) -> Bool {
        guard !orbNorm.isEmpty else { return false }
        let padX: CGFloat = 0.008
        let padY: CGFloat = 0.012
        let x = CGFloat(nx)
        let y = CGFloat(nyTop)
        return x >= orbNorm.minX - padX && x <= orbNorm.maxX + padX &&
               y >= orbNorm.minY - padY && y <= orbNorm.maxY + padY
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webReady = true
        onReady?()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let raw = message.body as? String,
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else {
            return
        }

        switch type {
        case "orbRectNorm":
            if let l = obj["left"] as? Double,
               let t = obj["top"] as? Double,
               let r = obj["right"] as? Double,
               let b = obj["bottom"] as? Double {
                orbNorm = CGRect(x: l, y: t, width: max(0, r - l), height: max(0, b - t))
            }
        case "telemetry":
            onTelemetry?(raw)
        case "activePreset":
            onActivePreset?(obj["id"] as? String)
        case "savePng":
            if let dataUrl = obj["dataUrl"] as? String, !dataUrl.isEmpty {
                onSavePng?(dataUrl)
            }
        default:
            break
        }
    }
}

// =============================================================================
// ОКНО 2: КОМПАКТНОЕ ПЛАВАЮЩЕЕ МЕНЮ НАСТРОЕК (НЕ СКРЫВАЕТ ЯРЛЫКИ И DOCK)
// =============================================================================
final class BorderlessKeyWindow: NSWindow {
    override var canBecomeKey: Bool { return true }
    override var canBecomeMain: Bool { return true }
}

final class SettingsWindowController: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    let window: BorderlessKeyWindow
    let webView: WKWebView
    private var webReady = false
    private var hasLoaded = false
    private var positionedOnce = false

    var onForwardToWallpaper: ((String) -> Void)?
    var onActivePresetChanged: ((String?) -> Void)?
    var onHideRequested: (() -> Void)?

    var isVisible: Bool { window.isVisible }

    init(processPool: WKProcessPool) {
        window = BorderlessKeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: 374, height: 760),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false

        let config = WKWebViewConfiguration()
        config.processPool = processPool
        config.websiteDataStore = .default()
        let roleScript = WKUserScript(
            source: "window.__SOOSTERIA_HOST_ROLE__ = 'menu'; window.__SOOSTERIA_PLATFORM__ = 'macos';",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(roleScript)

        webView = WKWebView(frame: window.contentRect(forFrameRect: window.frame), configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.wantsLayer = true
        webView.layer?.cornerRadius = 22
        webView.layer?.masksToBounds = true
        webView.setValue(false, forKey: "drawsBackground")

        super.init()

        config.userContentController.add(WeakScriptHandler(self), name: "soosteria")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        window.contentView = webView
    }

    func showPanel() {
        if !positionedOnce {
            let screen = NSScreen.screens.first
            let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 875)
            let w: CGFloat = 374
            let h: CGFloat = min(780, max(440, vf.height - 44))
            let margin: CGFloat = 22
            let x = vf.maxX - w - margin
            let y = vf.maxY - h - margin
            window.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
            positionedOnce = true
        }

        if !hasLoaded {
            hasLoaded = true
            if let url = Bundle.main.url(forResource: "wallpaper", withExtension: "html") {
                webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            }
        }

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func hidePanel() {
        window.orderOut(nil)
    }

    func sendJson(_ json: String, forceWhenHidden: Bool = false) {
        guard webReady && (window.isVisible || forceWhenHidden) else { return }
        sendJsonToWebView(webView, ready: webReady, json: json)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        webReady = true
    }

    // Enable <input type="file"> for uploading custom logos (PNG, SVG, JPG, WebP)
    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping ([URL]?) -> Void
    ) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.allowedContentTypes = [.png, .svg, .jpeg, .webP]
        panel.beginSheetModal(for: window) { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let raw = message.body as? String,
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else {
            return
        }

        switch type {
        case "startDrag":
            if let event = NSApp.currentEvent {
                window.performDrag(with: event)
            }
        case "hideMenu":
            onHideRequested?()
        case "syncState", "syncCustomLogo", "action":
            onForwardToWallpaper?(raw)
            if type == "syncState",
               let stateDict = obj["state"] as? [String: Any],
               let presetId = stateDict["activePreset"] as? String {
                onActivePresetChanged?(presetId)
            }
        default:
            break
        }
    }
}

// =============================================================================
// ГЛАВНЫЙ КОНТРОЛЛЕР ПРИЛОЖЕНИЯ (MENU BAR + 60 Гц ТРЕКЕР КУРСОРА + АВТОПАУЗА)
// =============================================================================
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let sharedProcessPool = WKProcessPool()
    private var wallpaperController: WallpaperWindowController!
    private var settingsController: SettingsWindowController!
    private var statusItem: NSStatusItem!

    private var menuToggleSettings: NSMenuItem!
    private var menuToggleOrb: NSMenuItem!
    private var menuPause: NSMenuItem!
    private var menuAutostart: NSMenuItem!
    private var presetMenuItems: [String: NSMenuItem] = [:]

    private var cursorTimer: Timer?
    private var monitorTimer: Timer?

    private var lastCursorPoint: NSPoint = NSPoint(x: -99999, y: -99999)
    private var wasLeftDown = false
    private var lastMoveTime: TimeInterval = 0

    private var manualPaused = false
    private var autoPaused = false
    private var screenAsleep = false
    private var showDesktopOrb = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single-instance check: if already running, open settings in existing instance and exit
        let myPid = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? kBundleId)
        if running.contains(where: { $0.processIdentifier != myPid }) {
            DistributedNotificationCenter.default().post(name: kOpenSettingsNotification, object: nil)
            NSApp.terminate(nil)
            return
        }

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleExternalOpenSettings),
            name: kOpenSettingsNotification,
            object: nil
        )

        setupWindows()
        setupStatusBar()
        setupObservers()
        startTimers()
    }

    func applicationWillTerminate(_ notification: Notification) {
        cursorTimer?.invalidate()
        monitorTimer?.invalidate()
        DistributedNotificationCenter.default().removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    private func setupWindows() {
        wallpaperController = WallpaperWindowController(processPool: sharedProcessPool)
        settingsController = SettingsWindowController(processPool: sharedProcessPool)

        wallpaperController.onTelemetry = { [weak self] json in
            self?.settingsController.sendJson(json)
        }
        wallpaperController.onActivePreset = { [weak self] presetId in
            self?.updatePresetCheckmarks(presetId)
        }
        wallpaperController.onSavePng = { [weak self] dataUrl in
            self?.handleSavePng(dataUrl: dataUrl)
        }
        wallpaperController.onReady = { [weak self] in
            self?.syncInitialOrbAnchor()
        }

        settingsController.onForwardToWallpaper = { [weak self] json in
            self?.wallpaperController.sendJson(json)
        }
        settingsController.onActivePresetChanged = { [weak self] presetId in
            self?.updatePresetCheckmarks(presetId)
        }
        settingsController.onHideRequested = { [weak self] in
            self?.setSettingsVisible(false)
        }

        wallpaperController.showAndDock()
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem.button {
            if let appIcon = NSApp.applicationIconImage?.copy() as? NSImage {
                appIcon.size = NSSize(width: 18, height: 18)
                btn.image = appIcon
            } else {
                btn.title = "S"
            }
            btn.toolTip = "SOOSTERIA Color Flow 1.0 · www.soosteria.pro"
        }

        let menu = NSMenu()
        let titleItem = NSMenuItem(title: "SOOSTERIA Color Flow 1.0", action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        menu.addItem(.separator())

        menuToggleSettings = NSMenuItem(title: "Открыть меню настроек", action: #selector(toggleSettingsAction), keyEquivalent: ",")
        menuToggleSettings.target = self
        menu.addItem(menuToggleSettings)

        // Submenu with all 8 presets
        let presetsRoot = NSMenuItem(title: "Пресеты", action: nil, keyEquivalent: "")
        let presetsSubmenu = NSMenu()
        for preset in kPresets {
            let item = NSMenuItem(title: preset.title, action: #selector(selectPresetFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.id
            item.state = (preset.id == "cyber") ? .on : .off
            presetMenuItems[preset.id] = item
            presetsSubmenu.addItem(item)
        }
        presetsRoot.submenu = presetsSubmenu
        menu.addItem(presetsRoot)

        menuToggleOrb = NSMenuItem(title: "Кнопка меню на рабочем столе", action: #selector(toggleOrbAction), keyEquivalent: "")
        menuToggleOrb.target = self
        menuToggleOrb.state = showDesktopOrb ? .on : .off
        menu.addItem(menuToggleOrb)

        let splashItem = NSMenuItem(title: "Сделать всплеск краски", action: #selector(triggerSplashAction), keyEquivalent: " ")
        splashItem.target = self
        menu.addItem(splashItem)

        menuPause = NSMenuItem(title: "Пауза", action: #selector(togglePauseAction), keyEquivalent: "p")
        menuPause.target = self
        menuPause.state = .off
        menu.addItem(menuPause)

        menu.addItem(.separator())

        menuAutostart = NSMenuItem(title: "Запускать вместе с macOS", action: #selector(toggleAutostartAction), keyEquivalent: "")
        menuAutostart.target = self
        menuAutostart.state = isAutostartEnabled() ? .on : .off
        menu.addItem(menuAutostart)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Выход", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func setupObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScreenChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        let wsnc = NSWorkspace.shared.notificationCenter
        wsnc.addObserver(self, selector: #selector(handleScreenSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(handleScreenWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(handleScreenSleep), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        wsnc.addObserver(self, selector: #selector(handleScreenWake), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
    }

    private func startTimers() {
        let ct = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.pollDesktopCursor()
        }
        RunLoop.main.add(ct, forMode: .common)
        cursorTimer = ct

        let mt = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in
            self?.checkFullscreenAutoPause()
        }
        RunLoop.main.add(mt, forMode: .common)
        monitorTimer = mt
    }

    // MARK: - Actions

    @objc private func handleExternalOpenSettings() {
        setSettingsVisible(true)
    }

    @objc private func toggleSettingsAction() {
        setSettingsVisible(!settingsController.isVisible)
    }

    @objc private func selectPresetFromMenu(_ sender: NSMenuItem) {
        guard let presetId = sender.representedObject as? String else { return }
        updatePresetCheckmarks(presetId)
        let json = "{\"type\":\"selectPreset\",\"id\":\"\(presetId)\"}"
        wallpaperController.sendJson(json)
        settingsController.sendJson(json, forceWhenHidden: true)
    }

    @objc private func toggleOrbAction() {
        showDesktopOrb.toggle()
        menuToggleOrb.state = showDesktopOrb ? .on : .off
        if !settingsController.isVisible {
            wallpaperController.sendJson("{\"type\":\"setOrbVisible\",\"visible\":\(showDesktopOrb ? "true" : "false")}")
        }
    }

    @objc private func triggerSplashAction() {
        wallpaperController.sendJson("{\"type\":\"splash\",\"x\":0.5,\"y\":0.5}")
    }

    @objc private func togglePauseAction() {
        manualPaused.toggle()
        menuPause.state = manualPaused ? .on : .off
        updateEffectivePause()
    }

    @objc private func toggleAutostartAction() {
        let target = !isAutostartEnabled()
        setAutostart(enabled: target)
        menuAutostart.state = isAutostartEnabled() ? .on : .off
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    @objc private func handleScreenChange() {
        wallpaperController.updateScreenBounds()
        syncInitialOrbAnchor()
    }

    @objc private func handleScreenSleep() {
        screenAsleep = true
        updateEffectivePause()
    }

    @objc private func handleScreenWake() {
        screenAsleep = false
        wallpaperController.updateScreenBounds()
        updateEffectivePause()
    }

    // MARK: - Settings & Orb Sync

    private func updatePresetCheckmarks(_ activeId: String?) {
        for (id, item) in presetMenuItems {
            item.state = (activeId != nil && !activeId!.isEmpty && id == activeId) ? .on : .off
        }
    }

    private func syncInitialOrbAnchor() {
        guard let screen = NSScreen.screens.first else { return }
        let sf = screen.frame
        let vf = screen.visibleFrame
        let normRight = (vf.maxX - 22.0 - sf.minX) / max(1.0, sf.width)
        let normTop = (sf.maxY - (vf.maxY - 22.0)) / max(1.0, sf.height)
        let anchorJson = String(format: "{\"type\":\"setOrbAnchor\",\"normRight\":%.5f,\"normTop\":%.5f}", normRight, normTop)
        wallpaperController.sendJson(anchorJson)
        let orbVis = (showDesktopOrb && !settingsController.isVisible) ? "true" : "false"
        wallpaperController.sendJson("{\"type\":\"setOrbVisible\",\"visible\":\(orbVis)}")
    }

    private func setSettingsVisible(_ visible: Bool) {
        if visible {
            wallpaperController.sendJson("{\"type\":\"setOrbVisible\",\"visible\":false}")
            wallpaperController.sendJson("{\"type\":\"setTelemetry\",\"enabled\":true}")
            settingsController.showPanel()
            menuToggleSettings.title = "Свернуть меню настроек"
        } else {
            let wf = wallpaperController.window.frame
            let sf = settingsController.window.frame
            let normRight = (sf.maxX - wf.minX) / max(1.0, wf.width)
            let normTop = (wf.maxY - sf.maxY) / max(1.0, wf.height)

            settingsController.hidePanel()
            wallpaperController.sendJson("{\"type\":\"setTelemetry\",\"enabled\":false}")

            let anchorJson = String(format: "{\"type\":\"setOrbAnchor\",\"normRight\":%.5f,\"normTop\":%.5f}", normRight, normTop)
            wallpaperController.sendJson(anchorJson)
            wallpaperController.sendJson("{\"type\":\"setOrbVisible\",\"visible\":\(showDesktopOrb ? "true" : "false")}")
            menuToggleSettings.title = "Открыть меню настроек"
        }
    }

    // MARK: - 60 Hz Cursor Tracking (Zero Accessibility Permissions Required)

    private func pollDesktopCursor() {
        if manualPaused || autoPaused || screenAsleep { return }

        let loc = NSEvent.mouseLocation
        let isLeftDown = (NSEvent.pressedMouseButtons & 1) != 0
        let leftJustPressed = isLeftDown && !wasLeftDown
        wasLeftDown = isLeftDown

        if settingsController.isVisible && settingsController.window.frame.contains(loc) {
            return
        }

        let moved = abs(loc.x - lastCursorPoint.x) >= 0.5 || abs(loc.y - lastCursorPoint.y) >= 0.5
        if !moved && !leftJustPressed { return }

        let wf = wallpaperController.window.frame
        guard wf.width > 100 && wf.height > 100 else { return }

        let nx = Double((loc.x - wf.minX) / wf.width)
        let nyWebgl = Double((loc.y - wf.minY) / wf.height)
        let nyTop = 1.0 - nyWebgl

        guard nx >= 0.0 && nx <= 1.0 && nyWebgl >= 0.0 && nyWebgl <= 1.0 else { return }

        if moved {
            let now = CACurrentMediaTime()
            if now - lastMoveTime >= 0.015 {
                lastMoveTime = now
                lastCursorPoint = loc
                let json = String(
                    format: "{\"type\":\"move\",\"x\":%.4f,\"y\":%.4f,\"down\":%@}",
                    nx, nyWebgl, isLeftDown ? "true" : "false"
                )
                wallpaperController.sendJson(json)
            }
        }

        if leftJustPressed && isPointOverDesktop(loc) {
            lastCursorPoint = loc
            if !settingsController.isVisible && showDesktopOrb && wallpaperController.hitTestOrbNorm(nx: nx, nyTop: nyTop) {
                setSettingsVisible(true)
            } else {
                let json = String(format: "{\"type\":\"splash\",\"x\":%.4f,\"y\":%.4f}", nx, nyWebgl)
                wallpaperController.sendJson(json)
            }
        }
    }

    private func isPointOverDesktop(_ cocoaPoint: NSPoint) -> Bool {
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return true }
        let cgPoint = CGPoint(x: cocoaPoint.x, y: primaryHeight - cocoaPoint.y)
        let myPid = ProcessInfo.processInfo.processIdentifier

        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return true
        }

        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            guard let pid = info[kCGWindowOwnerPID as String] as? Int32, pid != myPid else { continue }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 { continue }
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            if rect.width < 10 || rect.height < 10 { continue }
            if rect.contains(cgPoint) {
                return false
            }
        }
        return true
    }

    // MARK: - Fullscreen Auto-Pause

    private func checkFullscreenAutoPause() {
        let shouldPause = isOtherAppFullscreen()
        if shouldPause != autoPaused {
            autoPaused = shouldPause
            updateEffectivePause()
        }
    }

    private func isOtherAppFullscreen() -> Bool {
        guard let sf = NSScreen.screens.first?.frame else { return false }
        let myPid = ProcessInfo.processInfo.processIdentifier

        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            guard let pid = info[kCGWindowOwnerPID as String] as? Int32, pid != myPid else { continue }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 { continue }
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict) else { continue }
            if rect.width >= sf.width - 2 && rect.height >= sf.height - 2 {
                return true
            }
        }
        return false
    }

    private func updateEffectivePause() {
        let paused = manualPaused || autoPaused || screenAsleep
        let json = "{\"type\":\"pause\",\"value\":\(paused ? "true" : "false")}"
        wallpaperController.sendJson(json)
        settingsController.sendJson(json)
    }

    // MARK: - Native PNG Export

    private func handleSavePng(dataUrl: String) {
        guard let commaIdx = dataUrl.firstIndex(of: ",") else { return }
        let b64 = String(dataUrl[dataUrl.index(after: commaIdx)...])
        guard let pngData = Data(base64Encoded: b64) else { return }

        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"

        let panel = NSSavePanel()
        panel.title = "Сохранить кадр SOOSTERIA Color Flow"
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "SOOSTERIA-ColorFlow-\(df.string(from: Date())).png"
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first

        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let destUrl = panel.url {
            do {
                try pngData.write(to: destUrl)
                settingsController.sendJson("{\"type\":\"toast\",\"text\":\"Изображение сохранено в PNG\"}")
            } catch {
                let alert = NSAlert()
                alert.messageText = "Не удалось сохранить PNG"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    // MARK: - LaunchAgent Autostart (~/Library/LaunchAgents)

    private var launchAgentUrl: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        return dir.appendingPathComponent("\(kLaunchAgentLabel).plist")
    }

    private func isAutostartEnabled() -> Bool {
        FileManager.default.fileExists(atPath: launchAgentUrl.path)
    }

    private func setAutostart(enabled: Bool) {
        let fm = FileManager.default
        if enabled {
            guard let execPath = Bundle.main.executablePath else { return }
            let dir = launchAgentUrl.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "Label": kLaunchAgentLabel,
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: launchAgentUrl)
            }
        } else {
            try? fm.removeItem(at: launchAgentUrl)
        }
    }
}

// Entry point
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
