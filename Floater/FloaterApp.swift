import AppKit
import ServiceManagement
import SwiftUI

@main
struct FloaterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Floater", systemImage: "circle.grid.3x3.fill") {
            Button("Open Floater") { appDelegate.showFloater() }
            Divider()
            Text("Shortcut: ⌘ Esc")
                .foregroundStyle(.secondary)
            Text("Mission Control gesture remains controlled by macOS.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            SettingsLink { Text("Settings…") }
            Button("Quit Floater") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
                .frame(width: 440, height: 390)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = FloaterModel()
    private var hotKeyManager: HotKeyManager?
    private var panel: FloaterPanel?
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        hotKeyManager = HotKeyManager { [weak self] in self?.toggleFloater() }
    }

    func showFloater() {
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

    func toggleFloater() {
        guard let panel, panel.isVisible else {
            showFloater()
            return
        }
        dismissFloater()
    }

    private func createPanel() {
        let panel = FloaterPanel(contentRect: NSRect(x: 0, y: 0, width: 600, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: FloaterView(model: model, onDismiss: { [weak self] in self?.dismissFloater() }))
        self.panel = panel
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel?.isVisible == true else { return event }
            if event.keyCode == 12, event.modifierFlags.contains(.command) {
                NSApp.terminate(nil)
                return nil
            }
            switch event.keyCode {
            case 53:
                if self.model.showingWindows { self.model.backToApps() }
                else { self.dismissFloater() }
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
                    self.dismissFloater()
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

    private func dismissFloater() {
        panel?.orderOut(nil)
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        if model.showingWindows { model.backToApps() }
    }

    private func screenUnderPointer() -> NSScreen {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main ?? NSScreen.screens[0]
    }
}

private final class FloaterPanel: NSPanel {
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

@MainActor
private final class LoginItemModel: ObservableObject {
    @Published private(set) var status = SMAppService.mainApp.status
    @Published private(set) var errorMessage: String?

    var isEnabled: Bool {
        status == .enabled || status == .requiresApproval
    }

    func refresh() {
        status = SMAppService.mainApp.status
    }

    func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            refresh()
        } catch {
            refresh()
            errorMessage = error.localizedDescription
        }
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

private struct SettingsView: View {
    @ObservedObject private var permission = SettingsPermissionModel()
    @ObservedObject private var loginItem = LoginItemModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Floater", systemImage: "circle.grid.3x3.fill")
                .font(.title2.weight(.semibold))
        Text("Open Floater with **Command–Escape**. The three or four finger Mission Control gesture is managed by macOS and cannot be reassigned by this app.")
                .foregroundStyle(.secondary)
            Divider()
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Start at Login")
                        .fontWeight(.medium)
                    Text(loginStatusDescription)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Start at Login", isOn: Binding(
                    get: { loginItem.isEnabled },
                    set: { loginItem.setEnabled($0) }
                ))
                .labelsHidden()
            }
            if loginItem.status == .requiresApproval {
                HStack {
                    Text("Allow Floater in Login Items to finish setup.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Login Items", action: loginItem.openLoginItemsSettings)
                }
            }
            if let errorMessage = loginItem.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Divider()
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: permission.trusted ? "checkmark.circle.fill" : "rectangle.on.rectangle")
                    .foregroundStyle(permission.trusted ? .green : .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Window access")
                        .fontWeight(.medium)
                    Text(permission.trusted ? "Accessibility access is enabled. Floater can try to raise the selected window." : "Optional. Without access, app switching still works; window titles and exact window selection may be limited.")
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
        .onAppear { loginItem.refresh() }
    }

    private var loginStatusDescription: String {
        switch loginItem.status {
        case .enabled:
            "Floater will be ready in the menu bar after you sign in."
        case .requiresApproval:
            "Waiting for approval in System Settings."
        case .notFound:
            "Move Floater to Applications, then try again."
        default:
            "Keep Floater in the menu bar and start it when you sign in."
        }
    }
}
