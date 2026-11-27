import SwiftUI
import AppKit
import ScreenCaptureKit

@main
struct MacScreenRecorderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var recorder = ScreenRecorder()

    var body: some Scene {
        Window("Mac Screen Recorder — 4K 60p", id: "main-settings") {
            ContentView(recorder: recorder)
                .frame(minWidth: 740, idealWidth: 780, maxWidth: 960, minHeight: 650, idealHeight: 680)
                .onAppear {
                    appDelegate.recorder = recorder
                }
        }
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            MenuBarControlView(recorder: recorder)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: recorder.isRecording ? "record.circle.fill" : "video.badge.waveform.fill")
                if recorder.isRecording {
                    Text(Self.shortDuration(recorder.elapsedSeconds))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                }
            }
        }
        .menuBarExtraStyle(.window)
    }

    private static func shortDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

@MainActor
final class AppWindowManager {
    static let shared = AppWindowManager()

    func showMainWindow(openWindowAction: OpenWindowAction? = nil) {
        NSApp.setActivationPolicy(.regular)
        openWindowAction?(id: "main-settings")

        for window in NSApp.windows where window.title.contains("Mac Screen Recorder") {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func minimizeToTaskBar() {
        for window in NSApp.windows where window.title.contains("Mac Screen Recorder") {
            window.orderOut(nil)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var recorder: ScreenRecorder?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = iconImage
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the Menu Bar / Dock when the main settings window is closed or minimized
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            Task { @MainActor in
                AppWindowManager.shared.showMainWindow()
            }
        }
        return true
    }

    // Native macOS Dock right-click menu for quick Start / Stop / Settings access from the Dock taskbar
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        guard let recorder = recorder else { return menu }

        let isRec = MainActor.assumeIsolated { recorder.isRecording }
        if isRec {
            let stopItem = NSMenuItem(title: "Stop Recording", action: #selector(dockStopRecording), keyEquivalent: "")
            stopItem.target = self
            menu.addItem(stopItem)
        } else {
            let startItem = NSMenuItem(title: "Start 4K 60p Recording", action: #selector(dockStartRecording), keyEquivalent: "")
            startItem.target = self
            menu.addItem(startItem)

            let regionItem = NSMenuItem(title: "Select Custom Screen Region...", action: #selector(dockSelectRegion), keyEquivalent: "")
            regionItem.target = self
            menu.addItem(regionItem)
        }

        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "More Options & Settings...", action: #selector(dockOpenSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        return menu
    }

    @objc private func dockStartRecording() {
        Task { @MainActor in
            await recorder?.startRecording()
        }
    }

    @objc private func dockStopRecording() {
        Task { @MainActor in
            await recorder?.stopRecording()
        }
    }

    @objc private func dockSelectRegion() {
        Task { @MainActor in
            recorder?.selectInteractiveRegion()
        }
    }

    @objc private func dockOpenSettings() {
        Task { @MainActor in
            AppWindowManager.shared.showMainWindow()
        }
    }
}

// MARK: - Compact Menu Bar Mini-Controller

struct MenuBarControlView: View {
    @ObservedObject var recorder: ScreenRecorder
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(spacing: 10) {
                Circle()
                    .fill(recorder.isRecording ? Color.red : Color.green)
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Mac Screen Recorder")
                        .font(.system(size: 13, weight: .bold))
                    Text(recorder.isRecording ? "Recording \(recorder.activeCaptureDimensions) @ \(recorder.frameRate)p" : "Ready • \(recorder.resolutionPreset.shortLabel) \(recorder.frameRate)p")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }

                Spacer()

                if recorder.isRecording {
                    Text(formatDuration(recorder.elapsedSeconds))
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.red.opacity(0.18))
                        .foregroundColor(.red)
                        .cornerRadius(6)
                }
            }

            Divider()

            // Primary Start / Stop Recording Action
            if recorder.isRecording {
                Button {
                    Task { await recorder.stopRecording() }
                } label: {
                    HStack {
                        Image(systemName: "stop.fill")
                        Text("Stop Recording")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                // Quick Target Summary & Action
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Mode", selection: $recorder.captureMode) {
                        Text("Window").tag(CaptureMode.window)
                        Text("Region").tag(CaptureMode.region)
                        Text("Display").tag(CaptureMode.display)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    if recorder.captureMode == .window {
                        Picker("Window", selection: $recorder.selectedWindow) {
                            if recorder.availableWindows.isEmpty {
                                Text("No Windows").tag(Optional<SCWindow>.none)
                            }
                            ForEach(recorder.availableWindows, id: \.windowID) { win in
                                let app = win.owningApplication?.applicationName ?? "App"
                                let title = win.title ?? "Window"
                                Text("[\(app)] \(title)")
                                    .lineLimit(1)
                                    .tag(Optional(win))
                            }
                        }
                        .labelsHidden()
                    } else if recorder.captureMode == .region {
                        HStack {
                            Text("Region: \(Int(recorder.customRegion.width)) × \(Int(recorder.customRegion.height)) pt")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button("Select Area...") {
                                recorder.selectInteractiveRegion()
                            }
                            .controlSize(.small)
                        }
                    }

                    Button {
                        Task { await recorder.startRecording() }
                    } label: {
                        HStack {
                            Image(systemName: "record.circle.fill")
                            Text(recorder.isPreparing ? "Starting..." : "Start Recording")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(recorder.isPreparing)
                }
            }

            if let savedURL = recorder.lastSavedFileURL, !recorder.isRecording {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([savedURL])
                } label: {
                    Label("Show Last Recording in Finder", systemImage: "folder")
                        .font(.system(size: 12))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundColor(.accentColor)
            }

            Divider()

            // Footer Actions: More Options / Settings & Quit
            HStack {
                Button {
                    AppWindowManager.shared.showMainWindow(openWindowAction: openWindow)
                } label: {
                    Label("More Options & Settings...", systemImage: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let mins = (total % 3600) / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
