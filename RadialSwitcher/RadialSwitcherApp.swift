import AppKit
import SwiftUI

@main
struct RadialSwitcherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Radial Switcher", systemImage: "circle.grid.3x3.fill") {
            Button("Show App Switcher") { appDelegate.showSwitcher() }
            Divider()
            Text("Shortcut: ⌘ Esc")
                .foregroundStyle(.secondary)
            Text("Mission Control gesture remains controlled by macOS.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            SettingsLink { Text("Settings…") }
            Button("Quit Radial Switcher") { NSApp.terminate(nil) }
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
                .frame(width: 440, height: 260)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = SwitcherModel()
    private var hotKeyManager: HotKeyManager?
    private var panel: SwitcherPanel?
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        hotKeyManager = HotKeyManager { [weak self] in self?.toggleSwitcher() }
    }

    func showSwitcher() {
        model.refresh()
        guard !model.apps.isEmpty else {
            NSSound.beep()
            return
        }
        if model.showingWindows { model.backToApps() }
        model.selectedAppIndex = 0
        if panel == nil { createPanel() }
        guard let panel else { return }
        let screen = screenUnderPointer()
        let size = NSSize(width: 600, height: 600)
        let origin = NSPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2)
        panel.setFrame(NSRect(origin: origin, size: size), display: false)
        panel.orderFrontRegardless()
        NSApp.activate()
        panel.makeKey()
        installKeyMonitor()
    }

    func toggleSwitcher() {
        guard let panel, panel.isVisible else {
            showSwitcher()
            return
        }
        dismissSwitcher()
    }

    private func createPanel() {
        let panel = SwitcherPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: SwitcherView(model: model, onDismiss: { [weak self] in self?.dismissSwitcher() }))
        self.panel = panel
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel?.isVisible == true else { return event }
            switch event.keyCode {
            case 53:
                if self.model.showingWindows { self.model.backToApps() }
                else { self.dismissSwitcher() }
                return nil
            case 123, 126:
                if self.model.showingWindows { self.model.selectNextWindow(delta: -1) }
                else { self.model.selectNextApp(delta: -1) }
                return nil
            case 124, 125:
                if self.model.showingWindows { self.model.selectNextWindow(delta: 1) }
                else { self.model.selectNextApp(delta: 1) }
                return nil
            case 36, 76:
                if self.model.showingWindows, let window = self.model.windows[safe: self.model.selectedWindowIndex] {
                    self.dismissSwitcher()
                    self.model.activateWindow(window)
                } else if let app = self.model.apps[safe: self.model.selectedAppIndex] {
                    self.model.openApp(app)
                }
                return nil
            default:
                return event
            }
        }
    }

    private func dismissSwitcher() {
        panel?.orderOut(nil)
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        if model.showingWindows { model.backToApps() }
    }

    private func screenUnderPointer() -> NSScreen {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main ?? NSScreen.screens[0]
    }
}

private final class SwitcherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

@MainActor
private final class SettingsPermissionModel: ObservableObject {
    @Published var trusted = AXIsProcessTrusted()

    func refresh() { trusted = AXIsProcessTrusted() }

    func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

private struct SettingsView: View {
    @ObservedObject private var permission = SettingsPermissionModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Radial Switcher", systemImage: "circle.grid.3x3.fill")
                .font(.title2.weight(.semibold))
        Text("Open the switcher with **Command–Escape**. The three or four finger Mission Control gesture is managed by macOS and cannot be reassigned by this app.")
                .foregroundStyle(.secondary)
            Divider()
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: permission.trusted ? "checkmark.circle.fill" : "rectangle.on.rectangle")
                    .foregroundStyle(permission.trusted ? .green : .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Window access")
                        .fontWeight(.medium)
                    Text(permission.trusted ? "Accessibility access is enabled. The switcher can try to raise the selected window." : "Optional. Without access, app switching still works; window titles and exact window selection may be limited.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !permission.trusted {
                    Button("Open Settings", action: permission.openSettings)
                }
            }
            Spacer()
            HStack { Spacer(); Button("Check Permission", action: permission.refresh) }
        }
        .padding(24)
    }
}
