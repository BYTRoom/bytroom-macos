import AppKit
import SwiftUI
import ApplicationServices
import QuartzCore

final class KeyboardLock: ObservableObject {
    @Published var active = false
    @Published var error: String?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var dismissError: DispatchWorkItem?
    private func showError(_ message: String) {
        dismissError?.cancel()
        error = message
        let work = DispatchWorkItem { [weak self] in self?.error = nil }
        dismissError = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }
    func refreshPermissionIfNeeded() {
        if error != nil && AXIsProcessTrusted() && error?.hasPrefix("Allow BytRoom") == true {
            dismissError?.cancel(); error = nil
        }
    }

    func start() {
        guard !active else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrusted() else {
            _ = AXIsProcessTrustedWithOptions(options)
            showError("Allow BytRoom in System Settings → Privacy & Security → Accessibility, then try again.")
            return
        }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        guard let eventTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask(mask), callback: { _, type, event, info in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let info = info {
                    let lock = Unmanaged<KeyboardLock>.fromOpaque(info).takeUnretainedValue()
                    DispatchQueue.main.async { lock.stop(); lock.showError("Keyboard protection was interrupted. Start it again to continue.") }
                }
                return Unmanaged.passUnretained(event)
            }
            return nil
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            showError("Could not start keyboard protection. Check Accessibility permission and try again.")
            return
        }
        tap = eventTap
        guard let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0) else {
            CFMachPortInvalidate(eventTap)
            tap = nil
            showError("Could not initialize keyboard protection. Please restart BytRoom and try again.")
            return
        }
        source = runLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: eventTap, enable: true)
        guard CGEvent.tapIsEnabled(tap: eventTap) else {
            stop()
            showError("Keyboard protection could not be enabled. Check Accessibility permission and restart BytRoom.")
            return
        }
        error = nil
        active = true
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
    func stop() {
        if let tap = tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil; source = nil; active = false
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
    deinit { stop() }
}

// A non-activating panel must explicitly accept the first mouse click.
final class LauncherHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let lock = KeyboardLock()
    let clipboard = ClipboardStore()
    var toolsWindow: NSWindow?
    var panel: NSPanel?
    var timer: Timer?
    var armed = true
    var status: NSStatusItem!
    var lastInside = Date()
    var showingScreen: NSScreen?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "BytRoom")
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Open BytRoom", action: #selector(openFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Stop keyboard cleaning", action: #selector(stopCleaning), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit BytRoom", action: #selector(quit), keyEquivalent: "q"))
        status.menu = menu
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.checkCorner() }
    }
    func checkCorner() {
        lock.refreshPermissionIfNeeded()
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
    @objc func openFromMenu() { show(on: NSScreen.main ?? NSScreen.screens[0]) }
    @objc func stopCleaning() { lock.stop(); panel?.close() }
    @objc func quit() { lock.stop(); NSApp.terminate(nil) }
    func showTools(settings: Bool) {
        hide()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = settings ? "BytRoom Settings" : "Clipboard History"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ToolsView(store: clipboard, settings: settings))
        window.center()
        toolsWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    func show(on screen: NSScreen) {
        if panel?.isVisible == true { return }
        let panel = NSPanel(contentRect: NSRect(x: screen.frame.minX, y: screen.frame.minY, width: 320, height: 320), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .floating; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = LauncherHostingView(rootView: LauncherView(lock: lock, openTools: { [weak self] settings in self?.showTools(settings: settings) }))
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
    var active = false
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(.ultraThinMaterial)
                Circle().fill(LinearGradient(colors: [active ? .mint.opacity(0.75) : .white.opacity(0.32), .white.opacity(0.06), .black.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing))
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
    @ObservedObject var lock: KeyboardLock
    let openTools: (Bool) -> Void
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
            GlassToolButton(symbol: lock.active ? "checkmark" : "keyboard", label: lock.active ? "Finish cleaning" : "Start Clean My PC", active: lock.active) {
                if lock.active { lock.stop() } else { lock.start() }
            }.position(x: 190, y: 260)
            GlassToolButton(symbol: "doc.on.clipboard", label: "Clipboard history") {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now); openTools(false)
            }.position(x: 155, y: 175)
            GlassToolButton(symbol: "gearshape", label: "Settings") {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now); openTools(true)
            }.position(x: 68, y: 130)
            if let error = lock.error {
                Text(error)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.25), lineWidth: 0.5))
                    .frame(maxWidth: 205)
                    .position(x: 165, y: 150)
                    .allowsHitTesting(false)
            }
        }.frame(width: 320, height: 320).clipped()
    }

}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
