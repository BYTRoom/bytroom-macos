import AppKit
import SwiftUI
import QuartzCore

// A non-activating panel must explicitly accept the first mouse click.
final class LauncherHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let clipboard = ClipboardStore()
    var clipboardWindow: NSWindow?
    var settingsWindow: NSWindow?
    var searchWindow: NSWindow?
    var nextWindow: NSWindow?
    var panel: NSPanel?
    var timer: Timer?
    var armed = true
    var status: NSStatusItem!
    var lastInside = Date()
    var showingScreen: NSScreen?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        LoginItemModel.shared.configureOnFirstLaunch()
        _ = BYTNextModel.shared
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "BytRoom")
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Open BytRoom", action: #selector(openFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Open BYTNext", action: #selector(openNextFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit BytRoom", action: #selector(quit), keyEquivalent: "q"))
        status.menu = menu
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.checkCorner() }
        if CommandLine.arguments.contains("--bytnext") { DispatchQueue.main.async { [weak self] in self?.openNext() } }
        if CommandLine.arguments.contains("--settings") { DispatchQueue.main.async { [weak self] in self?.showTools(settings: true) } }
    }
    func applicationDidBecomeActive(_ notification: Notification) { LoginItemModel.shared.refresh() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func checkCorner() {
        let point = NSEvent.mouseLocation
        if let panel = panel, panel.isVisible, let screen = showingScreen {
            let dx = point.x - screen.frame.minX
            let dy = point.y - screen.frame.minY
            let inside = dx >= 0 && dy >= 0 && hypot(dx, dy) < 310
            panel.ignoresMouseEvents = !inside
            if inside { lastInside = Date() }
            else if Date().timeIntervalSince(lastInside) > 0.3 { hide() }
            return
        }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return }
        let frame = screen.frame
        let inCorner = point.x <= frame.minX + 8 && point.y <= frame.minY + 8
        if inCorner && armed { armed = false; show(on: screen) }
        if point.x > frame.minX + 100 || point.y > frame.minY + 100 { armed = true }
    }
    func hide() {
        guard let panel = panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self, weak panel] in
            panel?.orderOut(nil)
            if self?.panel === panel { self?.panel = nil }
        }
    }
    @objc func openFromMenu() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        show(on: screen)
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func openNextFromMenu() { openNext() }
    @objc func openSettingsFromMenu() { showTools(settings: true) }
    func configureTitleBar(_ window: NSWindow) {
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = false
        window.styleMask.remove(.fullSizeContentView)
        window.isMovableByWindowBackground = false
        window.hasShadow = true
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(kind)?.isHidden = false
        }
    }
    func showTools(settings: Bool) {
        hide()
        if let existing = settings ? settingsWindow : clipboardWindow {
            showExistingWindow(existing)
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: settings ? 500 : 440, height: settings ? 700 : 400), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = settings ? "Settings" : "BYTClip"
        configureTitleBar(window)
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: ToolsView(store: clipboard, settings: settings))
        window.center()
        if settings { settingsWindow = window } else { clipboardWindow = window }
        presentFromCorner(window)
    }
    private func showExistingWindow(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }
    func showSearch() {
        hide()
        if let window = searchWindow { showExistingWindow(window); return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 580), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "BYTSearch"
        configureTitleBar(window)
        window.isOpaque = true
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: FolderSearchView())
        window.center(); searchWindow = window
        presentFromCorner(window)
    }
    func presentFromCorner(_ window: NSWindow) {
        let destination = window.frame
        NSApp.activate(ignoringOtherApps: true)
        guard let screen = showingScreen ?? NSScreen.main ?? NSScreen.screens.first,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let start = NSRect(x: screen.visibleFrame.minX + 20, y: screen.visibleFrame.minY + 20, width: destination.width, height: destination.height)
        window.setFrame(start, display: false)
        window.alphaValue = 0
        window.makeKeyAndOrderFront(nil)
        let overshoot = destination.offsetBy(dx: 16, dy: 12)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.38
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.18, 0.75, 0.24, 1.0)
            window.animator().setFrame(overshoot, display: true)
            window.animator().alphaValue = 1
        } completionHandler: { [weak window] in
            guard let window = window, window.isVisible else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                window.animator().setFrame(destination, display: true)
            }
        }
    }
    func openNext() {
        hide()
        if let window = nextWindow { showExistingWindow(window); return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 490), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "BYTNext"; configureTitleBar(window); window.isOpaque = true; window.backgroundColor = .windowBackgroundColor; window.isReleasedWhenClosed = false; window.delegate = self
        window.contentView = NSHostingView(rootView: BYTNextView())
        window.center(); nextWindow = window; presentFromCorner(window)
    }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === clipboardWindow { clipboardWindow = nil }
        else if window === settingsWindow { settingsWindow = nil }
        else if window === searchWindow { searchWindow = nil }
        else if window === nextWindow { nextWindow = nil }
        else { return }
        window.contentView = nil
    }
    func show(on screen: NSScreen) {
        if panel?.isVisible == true { return }
        let panel = NSPanel(contentRect: NSRect(x: screen.frame.minX, y: screen.frame.minY, width: 320, height: 320), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .floating; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = LauncherHostingView(rootView: LauncherView(openTools: { [weak self] settings in self?.showTools(settings: settings) }, openSearch: { [weak self] in self?.showSearch() }, openNext: { [weak self] in self?.openNext() }))
        panel.alphaValue = 0
        self.panel = panel; showingScreen = screen; lastInside = Date()
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.22
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

}

struct GlassToolButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(.ultraThinMaterial)
                Circle().fill(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0.06), .black.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().stroke(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.12), .white.opacity(0.32)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                Image(systemName: symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(.white)
            }.frame(width: 68, height: 68).shadow(color: .black.opacity(0.22), radius: 12, y: 6)
                .scaleEffect(hovered && !reduceMotion ? 1.1 : 1)
        }.buttonStyle(GlassPressStyle()).accessibilityLabel(label)
            .onHover { inside in
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7)) { hovered = inside }
                if inside { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            }
    }
}
struct GlassPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct LauncherView: View {
    let openTools: (Bool) -> Void
    let openSearch: () -> Void
    let openNext: () -> Void
    var body: some View {
        ZStack(alignment: .topLeading) {
            // SwiftPM's resource bundle is embedded in the app's Resources directory.
            if let root = Bundle.main.resourceURL,
               let image = NSImage(contentsOf: root.appendingPathComponent("BytRoom_BytRoom.bundle/Resources/LogoTransparent.png")) {
                ZStack {
                    Circle().fill(.ultraThinMaterial)
                    Circle().fill(LinearGradient(colors: [.white.opacity(0.25), .clear, .black.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Circle().stroke(.white.opacity(0.45), lineWidth: 1)
                    Image(nsImage: image).resizable().scaledToFit().frame(width: 78, height: 78)
                }.frame(width: 94, height: 94).clipShape(Circle())
                    .position(x: 65, y: 255).accessibilityLabel("BytRoom")
            }
            GlassToolButton(symbol: "magnifyingglass", label: "BYTSearch") {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now); openSearch()
            }.position(x: 190, y: 260)
            GlassToolButton(symbol: "arrow.left.arrow.right", label: "BYTNext") {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now); openNext()
            }.position(x: 245, y: 175)
            GlassToolButton(symbol: "doc.on.clipboard", label: "BYTClip") {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now); openTools(false)
            }.position(x: 155, y: 175)
            GlassToolButton(symbol: "gearshape", label: "Settings") {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now); openTools(true)
            }.position(x: 68, y: 130)

        }.frame(width: 320, height: 320).clipped()
    }

}

if CommandLine.arguments.contains("--login-item-status") {
    print(LoginItemModel.shared.detail)
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
