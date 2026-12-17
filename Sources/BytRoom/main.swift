import AppKit
import SwiftUI
import ApplicationServices
import QuartzCore

final class KeyboardLock: ObservableObject {
    @Published var active = false
    @Published var error: String?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    func start() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            error = "Allow BytRoom in System Settings → Privacy & Security → Accessibility, then try again."
            return
        }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        guard let eventTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask(mask), callback: { _, type, event, info in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let info = info {
                    let lock = Unmanaged<KeyboardLock>.fromOpaque(info).takeUnretainedValue()
                    DispatchQueue.main.async { lock.stop(); lock.error = "Keyboard protection was interrupted. Start it again to continue." }
                }
                return Unmanaged.passUnretained(event)
            }
            return nil
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            error = "Could not start keyboard protection. Check Accessibility permission and try again."
            return
        }
        tap = eventTap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: eventTap, enable: true)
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

final class AppDelegate: NSObject, NSApplicationDelegate {
    let lock = KeyboardLock()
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
        let point = NSEvent.mouseLocation
        if let panel = panel, panel.isVisible, let screen = showingScreen {
            let dx = point.x - screen.frame.minX
            let dy = point.y - screen.frame.minY
            let inside = dx >= 0 && dy >= 0 && hypot(dx, dy) < 310
            panel.ignoresMouseEvents = !inside
            if inside { lastInside = Date() }
            else if Date().timeIntervalSince(lastInside) > 0.65 { hide() }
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
    func show(on screen: NSScreen) {
        if panel?.isVisible == true { return }
        let panel = NSPanel(contentRect: NSRect(x: screen.frame.minX, y: screen.frame.minY, width: 320, height: 320), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .floating; panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: LauncherView(lock: lock))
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

struct QuarterDisc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: 0, y: rect.height)
        path.move(to: center)
        path.addArc(center: center, radius: rect.width, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        path.closeSubpath()
        return path
    }
}

struct LauncherView: View {
    @ObservedObject var lock: KeyboardLock
    @State private var hovered = false
    var body: some View {
        ZStack(alignment: .topLeading) {
            // SwiftPM's resource bundle is embedded in the app's Resources directory.
            if let root = Bundle.main.resourceURL,
               let image = NSImage(contentsOf: root.appendingPathComponent("BytRoom_BytRoom.bundle/Resources/LogoTransparent.png")) {
                Image(nsImage: image).resizable().scaledToFit()
                    .frame(width: 116, height: 116)
                    .position(x: 58, y: 262)
                    .accessibilityLabel("BytRoom")
            }
            Button {
                if lock.active { lock.stop() } else { lock.start() }
            } label: {
                ZStack {
                    Circle().fill(.ultraThinMaterial)
                    Circle().fill(LinearGradient(colors: [lock.active ? .mint.opacity(0.75) : .white.opacity(0.32), .white.opacity(0.06), .black.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Circle().stroke(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.12), .white.opacity(0.32)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    Image(systemName: lock.active ? "checkmark" : "keyboard")
                        .font(.system(size: 23, weight: .medium)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                }.frame(width: 68, height: 68)
                    .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
                    .scaleEffect(hovered ? 1.1 : 1)
            }.buttonStyle(.plain)
                .accessibilityLabel(lock.active ? "Finish cleaning" : "Start Clean My PC")
                .onHover { inside in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { hovered = inside }
                    if inside { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                }
                .position(x: 151, y: 168)
            if hovered || lock.error != nil {
                Text(lock.error ?? (lock.active ? "Finish cleaning" : "Clean My PC"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.25), lineWidth: 0.5))
                    .frame(maxWidth: 205)
                    .position(x: 155, y: 225)
                    .allowsHitTesting(false)
            }
        }.frame(width: 320, height: 320).clipped()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
