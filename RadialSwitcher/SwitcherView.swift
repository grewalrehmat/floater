import AppKit
import SwiftUI

struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { onDismiss() }

            ZStack {
                Circle()
                    .fill(.regularMaterial)
                    .environment(\.colorScheme, .dark)
                    .overlay { Circle().fill(Color.black.opacity(0.30)) }
                    .frame(width: 480, height: 480)
                Circle().stroke(.white.opacity(0.12), lineWidth: 1)
                    .frame(width: 480, height: 480)

                Group {
                    if model.showingWindows {
                        windowPicker
                            .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                            .frame(width: 500, height: 500)
                    } else {
                        appWheel
                            .transition(.opacity)
                            .frame(width: 480, height: 480)
                            .clipShape(Circle())
                    }
                }
            }
            .frame(width: 600, height: 600)
            .shadow(color: .black.opacity(0.32), radius: 28, y: 10)
            .contentShape(Rectangle())
            .onTapGesture {} // Keep clicks inside the panel from reaching the dismissing backdrop.
            .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.32, dampingFraction: 0.84), value: model.showingWindows)
        }
        .frame(width: 600, height: 600)
    }

    private var appWheel: some View {
        GeometryReader { geometry in
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
            let radius = wheelRadius(for: model.apps.count, size: geometry.size)
            ZStack {
                ForEach(Array(model.apps.enumerated()), id: \.element.id) { index, app in
                    AppOrbitButton(app: app, selected: index == model.selectedAppIndex) {
                        model.selectedAppIndex = index
                        // Let macOS show its Screen Recording approval sheet in front of the picker.
                        // The first capture request can otherwise leave the sheet obscured.
                        if !model.refreshScreenCapturePermission() { onDismiss() }
                        model.openApp(app)
                    }
                    .position(point(index: index, count: model.apps.count, center: center, radius: radius))
                }
            }
        }
    }

    private var windowPicker: some View {
        VStack(spacing: 18) {
            ZStack {
                if let app = model.selectedApp {
                    Image(nsImage: app.icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 48, height: 48)
                }
                HStack {
                    Button { model.backToApps() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.86))
                            .frame(width: 32, height: 32)
                            .background(.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to apps")
                    Spacer()
                }
            }
            .frame(height: 50)

            if model.windows.isEmpty {
                if let app = model.selectedApp {
                    Button {
                        onDismiss()
                        model.activateApp(app)
                    } label: {
                        Image(nsImage: app.icon)
                            .resizable()
                            .frame(width: 72, height: 72)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open selected app")
                }
            } else if model.windows.indices.contains(model.selectedWindowIndex) {
                HStack(spacing: 12) {
                    Button { model.selectNextWindow(delta: -1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 34, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Previous window")
                    .opacity(model.windows.count > 1 ? 1 : 0)
                    .disabled(model.windows.count < 2)

                    let window = model.windows[model.selectedWindowIndex]
                    WindowCard(window: window, preview: model.previewImages[window.id], selected: true) {
                        onDismiss()
                        model.activateWindow(window)
                    }
                    .id(window.id)
                    .transition(.opacity)

                    Button { model.selectNextWindow(delta: 1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 34, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Next window")
                    .opacity(model.windows.count > 1 ? 1 : 0)
                    .disabled(model.windows.count < 2)
                }
                .foregroundStyle(.white.opacity(0.9))
                .animation(.easeInOut(duration: 0.18), value: model.selectedWindowIndex)
            }
        }
        .frame(width: 470, height: 420)
    }

    private func wheelRadius(for count: Int, size: CGSize) -> CGFloat {
        let available = min(size.width, size.height) * 0.34
        return min(available, min(160, max(158, CGFloat(count) * 15)))
    }

    private func point(index: Int, count: Int, center: CGPoint, radius: CGFloat) -> CGPoint {
        let angle = (2 * Double.pi * Double(index) / Double(max(count, 1))) - Double.pi / 2
        return CGPoint(x: center.x + CGFloat(cos(angle)) * radius, y: center.y + CGFloat(sin(angle)) * radius)
    }
}
private struct AppOrbitButton: View {
    let app: RunningApp
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(nsImage: app.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 62, height: 62)
                    .shadow(color: .black.opacity(0.30), radius: 7, y: 4)
                    .shadow(color: selected ? Color.blue.opacity(0.62) : .clear, radius: selected ? 22 : 0)
            }
            .frame(width: 88, height: 88)
            .scaleEffect(selected ? 1.07 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(app.name)
        .accessibilityHint("Show open windows")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(.spring(response: 0.28, dampingFraction: 0.74), value: selected)
    }
}

private struct WindowCard: View {
    let window: AppWindow
    let preview: NSImage?
    let selected: Bool
    let action: () -> Void
    private let previewSize = CGSize(width: 340, height: 214)

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(LinearGradient(colors: [.white.opacity(0.13), .white.opacity(0.035)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        if let preview {
                            Image(nsImage: preview)
                                .resizable()
                                .scaledToFill()
                                .frame(width: previewSize.width, height: previewSize.height)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else {
                            VStack(spacing: 10) {
                                HStack(spacing: 5) {
                                    Circle().fill(.red.opacity(0.85)).frame(width: 7, height: 7)
                                    Circle().fill(.yellow.opacity(0.8)).frame(width: 7, height: 7)
                                    Circle().fill(.green.opacity(0.8)).frame(width: 7, height: 7)
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.top, 10)
                                Spacer()
                                Image(systemName: "macwindow")
                                    .font(.system(size: 38, weight: .ultraLight))
                                    .foregroundStyle(.white.opacity(0.42))
                                Spacer()
                            }
                        }
                }
                .frame(width: previewSize.width, height: previewSize.height)
                Text(window.title)
                    .font(.system(size: 14, weight: selected ? .semibold : .medium))
                    .foregroundStyle(.white.opacity(selected ? 1 : 0.75))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(height: 40, alignment: .topLeading)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(selected ? Color.white.opacity(0.9) : .clear, lineWidth: 2)
            }
            .shadow(color: .black.opacity(0.32), radius: 9, y: 5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(window.title)
        .accessibilityHint("Activate this window")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
