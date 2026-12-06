import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import Foundation
import ScreenCaptureKit

struct RunningApp: Identifiable, Hashable {
    let id: pid_t
    let name: String
    let bundleIdentifier: String?
    let icon: NSImage
    let application: NSRunningApplication

    static func == (lhs: RunningApp, rhs: RunningApp) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct AppWindow: Identifiable, Hashable {
    let id: String
    let title: String
    let ownerPID: pid_t
    let accessibilityIndex: Int?
    let windowID: CGWindowID?
}

@MainActor
final class SwitcherModel: ObservableObject {
    @Published private(set) var apps: [RunningApp] = []
    @Published private(set) var windows: [AppWindow] = []
    @Published var selectedAppIndex = 0
    @Published var selectedWindowIndex = 0
    @Published var selectedApp: RunningApp?
    @Published var showingWindows = false
    @Published var accessibilityTrusted = AXIsProcessTrusted()
    @Published private(set) var screenCaptureAllowed = CGPreflightScreenCaptureAccess()
    @Published private(set) var isLoadingPreviews = false
    @Published private(set) var previewImages: [String: NSImage] = [:]
    @Published private(set) var previewCaptureIssue: String?

    private var recentPIDs: [pid_t] = []
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                Task { @MainActor [weak self] in
                    self?.handleWorkspaceNotification(note, name: name)
                }
            }
        }
    }

    deinit {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
    }

    func refresh() {
        accessibilityTrusted = AXIsProcessTrusted()
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != ownPID
        }
        // Include running GUI apps even when their windows are minimized, hidden, or on another Space.
        let candidates = running
        let byPID = Dictionary(uniqueKeysWithValues: candidates.map { ($0.processIdentifier, $0) })
        let ordered = recentPIDs.compactMap { byPID[$0] } + candidates.filter { !recentPIDs.contains($0.processIdentifier) }
        apps = ordered.map { app in
            RunningApp(
                id: app.processIdentifier,
                name: app.localizedName ?? "Application",
                bundleIdentifier: app.bundleIdentifier,
                icon: app.icon ?? NSImage(size: NSSize(width: 64, height: 64)),
                application: app
            )
        }
        selectedAppIndex = min(selectedAppIndex, max(0, apps.count - 1))
    }

    private func handleWorkspaceNotification(_ note: Notification, name: Notification.Name) {
        if name == NSWorkspace.didActivateApplicationNotification,
           let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            recordActivation(app.processIdentifier)
        }
        if !showingWindows { refresh() }
    }

    func recordActivation(_ pid: pid_t) {
        recentPIDs.removeAll { $0 == pid }
        recentPIDs.insert(pid, at: 0)
        if recentPIDs.count > 100 { recentPIDs.removeLast(recentPIDs.count - 100) }
    }

    func openApp(_ app: RunningApp) {
        _ = refreshScreenCapturePermission()
        selectedApp = app
        windows = windows(for: app)
        previewImages = [:]
        previewCaptureIssue = nil
        selectedWindowIndex = 0
        showingWindows = true
        Task { await loadScreenCaptureWindows(for: app) }
    }

    @discardableResult
    func refreshScreenCapturePermission() -> Bool {
        screenCaptureAllowed = CGPreflightScreenCaptureAccess()
        return screenCaptureAllowed
    }

    func backToApps() {
        showingWindows = false
        selectedApp = nil
        windows = []
        refresh()
    }

    func activateApp(_ app: RunningApp) {
        NSApp.yieldActivation(to: app.application)
        _ = app.application.activate()
    }

    func activateWindow(_ window: AppWindow) {
        guard let target = NSRunningApplication(processIdentifier: window.ownerPID) else { return }
        NSApp.yieldActivation(to: target)
        _ = target.activate()
        guard accessibilityTrusted, let index = window.accessibilityIndex else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard !target.isTerminated else { return }
            self?.raiseAccessibilityWindow(title: window.title, index: index, pid: window.ownerPID)
        }
    }

    func requestAccessibility() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    func requestScreenCapture() {
        screenCaptureAllowed = CGRequestScreenCaptureAccess()
        guard screenCaptureAllowed else {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        guard let selectedApp else { return }
        openApp(selectedApp)
    }

    func selectNextApp(delta: Int) {
        guard !apps.isEmpty else { return }
        selectedAppIndex = (selectedAppIndex + delta + apps.count) % apps.count
    }

    func selectNextWindow(delta: Int) {
        guard !windows.isEmpty else { return }
        selectedWindowIndex = (selectedWindowIndex + delta + windows.count) % windows.count
    }

    private func windows(for app: RunningApp) -> [AppWindow] {
        if accessibilityTrusted {
            let accessible = accessibilityWindows(pid: app.id)
            if !accessible.isEmpty { return accessible }
        }

        let matching = windowInfo().compactMap { info -> AppWindow? in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  pid == app.id,
                  let number = info[kCGWindowNumber as String] as? NSNumber,
                  let windowID = CGWindowID(exactly: number.uint32Value) else { return nil }
            let title = (info[kCGWindowName as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return AppWindow(id: "cg-\(windowID)", title: title, ownerPID: pid, accessibilityIndex: nil, windowID: windowID)
        }

        return matching.enumerated().map { index, item in
            let title = item.title.isEmpty ? "Window \(index + 1)" : item.title
            return AppWindow(id: item.id, title: title, ownerPID: item.ownerPID, accessibilityIndex: nil, windowID: item.windowID)
        }
    }

    private func windowInfo() -> [[String: Any]] {
        (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
            .filter { info in
                guard (info[kCGWindowLayer as String] as? Int ?? 0) == 0,
                      (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                      let rawBounds = info[kCGWindowBounds as String] as? NSDictionary,
                      let bounds = CGRect(dictionaryRepresentation: rawBounds as CFDictionary),
                      bounds.width >= 160,
                      bounds.height >= 96,
                      let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                      pid > 0 else { return false }
                return true
            }
    }

    private func accessibilityWindows(pid: pid_t) -> [AppWindow] {
        let appElement = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value) == .success,
              let elements = value as? [AXUIElement] else { return [] }
        return elements.enumerated().compactMap { index, element in
            var roleValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleValue) == .success,
                  (roleValue as? String) == (kAXWindowRole as String) else { return nil }

            var minimizedValue: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &minimizedValue) == .success,
               (minimizedValue as? Bool) == true { return nil }

            var sizeValue: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
               let sizeValue,
               CFGetTypeID(sizeValue) == AXValueGetTypeID() {
                let axSize = unsafeBitCast(sizeValue, to: AXValue.self)
                guard AXValueGetType(axSize) == .cgSize else { return nil }
                var size = CGSize.zero
                guard AXValueGetValue(axSize, .cgSize, &size), size.width >= 160, size.height >= 96 else { return nil }
            }

            var titleValue: CFTypeRef?
            let title: String
            if AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleValue) == .success,
               let value = titleValue as? String,
               !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                title = value
            } else {
                title = "Window \(index + 1)"
            }
            return AppWindow(id: "ax-\(index)-\(title)", title: title, ownerPID: pid, accessibilityIndex: index, windowID: nil)
        }
    }

    private func loadScreenCaptureWindows(for app: RunningApp) async {
        isLoadingPreviews = true
        previewCaptureIssue = nil
        defer { isLoadingPreviews = false }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            let shareableWindows = content.windows.filter { window in
                guard window.owningApplication?.processID == app.id,
                      window.windowLayer == 0,
                      window.frame.width >= 160,
                      window.frame.height >= 96 else { return false }
                return true
            }
            let records = shareableWindows.map { window in
                AppWindow(
                    id: "sc-\(window.windowID)",
                    title: window.title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? "Window",
                    ownerPID: app.id,
                    accessibilityIndex: nil,
                    windowID: window.windowID
                )
            }
            guard selectedApp?.id == app.id else { return }
            if !records.isEmpty { windows = records }
            selectedWindowIndex = min(selectedWindowIndex, max(0, windows.count - 1))

            var images: [String: NSImage] = [:]
            var firstCaptureError: Error?
            for window in shareableWindows {
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let configuration = SCStreamConfiguration()
                configuration.width = 560
                configuration.height = 340
                configuration.scalesToFit = true
                configuration.showsCursor = false
                configuration.capturesAudio = false
                configuration.ignoreShadowsSingleWindow = true
                do {
                    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                    let thumbnail = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                    images["sc-\(window.windowID)"] = thumbnail
                } catch {
                    firstCaptureError = firstCaptureError ?? error
                }
            }
            guard selectedApp?.id == app.id else { return }
            previewImages = images
            if shareableWindows.isEmpty {
                previewCaptureIssue = "macOS did not return any on-screen windows for this app."
            } else if images.isEmpty {
                previewCaptureIssue = firstCaptureError?.localizedDescription ?? "macOS did not provide a preview for these windows."
            }
        } catch {
            screenCaptureAllowed = CGPreflightScreenCaptureAccess()
            previewCaptureIssue = error.localizedDescription
        }
    }

    private func raiseAccessibilityWindow(title: String, index: Int, pid: pid_t) {
        let appElement = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value) == .success,
              let elements = value as? [AXUIElement],
              elements.indices.contains(index) else { return }
        let element = elements[index]
        var titleValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleValue) == .success,
              (titleValue as? String) == title else { return }
        _ = AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

private extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
