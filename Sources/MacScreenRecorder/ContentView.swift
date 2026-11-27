import SwiftUI
import AppKit
import ScreenCaptureKit

struct ContentView: View {
    @ObservedObject var recorder: ScreenRecorder

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()

            VStack(alignment: .leading, spacing: 18) {
                if let error = recorder.errorMessage {
                    permissionErrorBanner(error)
                }

                captureSourceCard
                encodingAndAudioCard

                if let savedURL = recorder.lastSavedFileURL {
                    savedFileBanner(savedURL)
                }

                Spacer(minLength: 8)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 22)

            Divider()

            footerControlBar
        }
        .background(Color(NSColor.windowBackgroundColor))
    }

    // MARK: - Header Bar

    private var headerBar: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(
                        LinearGradient(
                            colors: [.red, Color(red: 0.78, green: 0.08, blue: 0.22)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 38, height: 38)

                Image(systemName: recorder.isRecording ? "record.circle.fill" : "play.rectangle.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("Mac Screen Recorder")
                        .font(.system(size: 16, weight: .bold))

                    Text("4K 60p")
                        .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.cyan.opacity(0.2))
                        .foregroundColor(.cyan)
                        .cornerRadius(5)
                }

                Text(recorder.statusMessage)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if recorder.isRecording {
                liveTelemetryBadge
            }

            Button {
                Task { await recorder.refreshShareableContent() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .help("Refresh available browser windows and displays")

            Button {
                AppWindowManager.shared.minimizeToTaskBar()
            } label: {
                Label("Minimize to Task Bar", systemImage: "menubar.dock.rectangle")
            }
            .buttonStyle(.bordered)
            .help("Hide this window and control recording from the Menu Bar or Dock icon")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Color(NSColor.controlBackgroundColor))
    }

    private var liveTelemetryBadge: some View {
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                Text(formatDuration(recorder.elapsedSeconds))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
            }

            Divider().frame(height: 14)

            Text(recorder.activeCaptureDimensions)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundColor(.cyan)

            Divider().frame(height: 14)

            Text(String(format: "%.0f FPS", recorder.liveFPS))
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundColor(.green)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.black.opacity(0.22))
        .cornerRadius(8)
    }

    // MARK: - Permission Banner

    private func permissionErrorBanner(_ message: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundColor(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Screen & Audio Permission Required (or Stale Build Signature)")
                    .font(.system(size: 12.5, weight: .bold))
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Button("Reset Stale Permission") {
                Task { await recorder.resetAndRequestPermission() }
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .controlSize(.small)
            .help("Clears the old build's TCC hash and triggers a fresh macOS permission prompt")

            Button("Open System Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.orange.opacity(0.12))
        .cornerRadius(10)
    }

    // MARK: - Card 1: Capture Target

    private var captureSourceCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Capture Mode", selection: $recorder.captureMode) {
                    ForEach(CaptureMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .disabled(recorder.isRecording)

                switch recorder.captureMode {
                case .window:
                    HStack(spacing: 10) {
                        Text("Window:")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(width: 65, alignment: .leading)

                        Picker("Window", selection: $recorder.selectedWindow) {
                            if recorder.availableWindows.isEmpty {
                                Text("No windows found — click Refresh").tag(Optional<SCWindow>.none)
                            }
                            ForEach(recorder.availableWindows, id: \.windowID) { window in
                                let appName = window.owningApplication?.applicationName ?? "App"
                                let title = window.title ?? "Untitled"
                                let sizeStr = "\(Int(window.frame.width))×\(Int(window.frame.height))"
                                Text("[\(appName)] \(title) (\(sizeStr))")
                                    .tag(Optional(window))
                            }
                        }
                        .labelsHidden()
                        .disabled(recorder.isRecording)
                    }

                case .region:
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Button {
                                recorder.selectInteractiveRegion()
                            } label: {
                                Label("Select / Adjust Region on Screen...", systemImage: "viewfinder")
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.cyan)
                            .disabled(recorder.isRecording)

                            Button {
                                recorder.toggleSavedRegionHighlight()
                            } label: {
                                Label(
                                    recorder.isHighlightingSavedRegion ? "Hide Area Highlight" : "Highlight Saved Area",
                                    systemImage: recorder.isHighlightingSavedRegion ? "eye.slash.fill" : "eye.fill"
                                )
                                .font(.system(size: 12, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .tint(recorder.isHighlightingSavedRegion ? .yellow : nil)
                            .disabled(recorder.isRecording)
                            .help("Show a glowing border on screen around your remembered recording area")

                            Spacer()

                            Picker("Display", selection: $recorder.selectedDisplay) {
                                ForEach(recorder.availableDisplays, id: \.displayID) { display in
                                    Text("Display \(display.displayID)")
                                        .tag(Optional(display))
                                }
                            }
                            .labelsHidden()
                            .frame(width: 125)
                            .disabled(recorder.isRecording)
                        }

                        HStack(spacing: 12) {
                            Text("Aspect Ratio:")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondary)

                            Picker("Aspect Ratio", selection: Binding(
                                get: { recorder.regionAspectRatio },
                                set: { recorder.applyAspectRatioPreset($0) }
                            )) {
                                ForEach(RegionAspectRatio.allCases) { ratio in
                                    Text(ratio.rawValue).tag(ratio)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(maxWidth: 360)
                            .disabled(recorder.isRecording)

                            Spacer()

                            HStack(spacing: 5) {
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 11))
                                    .foregroundColor(.cyan)
                                Text("Saved Area: \(Int(recorder.customRegion.width)) × \(Int(recorder.customRegion.height)) pt at (\(Int(recorder.customRegion.origin.x)), \(Int(recorder.customRegion.origin.y)))")
                                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                case .display:
                    HStack(spacing: 10) {
                        Text("Display:")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(width: 65, alignment: .leading)

                        Picker("Target Display", selection: $recorder.selectedDisplay) {
                            ForEach(recorder.availableDisplays, id: \.displayID) { display in
                                Text("Display \(display.displayID) (\(display.width) × \(display.height) pt)")
                                    .tag(Optional(display))
                            }
                        }
                        .labelsHidden()
                        .disabled(recorder.isRecording)
                    }
                }
            }
            .padding(14)
        } label: {
            Label("Capture Source", systemImage: "macwindow")
                .font(.system(size: 13.5, weight: .bold))
        }
    }

    // MARK: - Card 2: Video Quality, Audio & Behavior

    private var encodingAndAudioCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 16) {
                // 2x2 Grid for Video Settings
                Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 14) {
                    GridRow {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Resolution")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.secondary)
                            Picker("Resolution", selection: $recorder.resolutionPreset) {
                                ForEach(OutputResolutionPreset.allCases) { preset in
                                    Text(preset.rawValue).tag(preset)
                                }
                            }
                            .labelsHidden()
                            .disabled(recorder.isRecording)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Frame Rate")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.secondary)
                            Picker("Frame Rate", selection: $recorder.frameRate) {
                                Text("60 FPS (60p Smooth)").tag(60)
                                Text("30 FPS (30p Standard)").tag(30)
                            }
                            .labelsHidden()
                            .disabled(recorder.isRecording)
                        }
                    }

                    GridRow {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Hardware Codec")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.secondary)
                            Picker("Codec", selection: $recorder.videoCodec) {
                                ForEach(VideoCodecChoice.allCases) { codec in
                                    Text(codec.rawValue).tag(codec)
                                }
                            }
                            .labelsHidden()
                            .disabled(recorder.isRecording)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Video Bitrate")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.secondary)
                            Picker("Bitrate", selection: $recorder.bitratePreset) {
                                ForEach(BitratePreset.allCases) { preset in
                                    Text(preset.rawValue).tag(preset)
                                }
                            }
                            .labelsHidden()
                            .disabled(recorder.isRecording)
                        }
                    }
                }

                Divider()

                // Toggles row
                HStack(spacing: 20) {
                    Toggle("System Audio (48kHz AAC)", isOn: $recorder.captureSystemAudio)
                        .disabled(recorder.isRecording)

                    Toggle("Hide Mouse Cursor", isOn: $recorder.hideCursor)
                        .disabled(recorder.isRecording)

                    Toggle("Auto-Minimize to Task Bar on Record", isOn: $recorder.autoMinimizeOnRecord)
                }
                .font(.system(size: 12.5))

                Divider()

                // Output Directory Row
                HStack(spacing: 8) {
                    Image(systemName: "folder.fill")
                        .foregroundColor(.accentColor)
                    Text("Save To:")
                        .font(.system(size: 12, weight: .medium))
                    Text(recorder.outputDirectory.path)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    Button("Change Folder...") {
                        chooseOutputDirectory()
                    }
                    .controlSize(.small)
                    .disabled(recorder.isRecording)
                }
            }
            .padding(14)
        } label: {
            Label("Quality, Audio & Options", systemImage: "slider.horizontal.3")
                .font(.system(size: 13.5, weight: .bold))
        }
    }

    // MARK: - Saved File Banner

    private func savedFileBanner(_ fileURL: URL) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(.green)

            Text("Saved: \(fileURL.lastPathComponent)")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)

            Spacer()

            Button("Play") {
                NSWorkspace.shared.open(fileURL)
            }
            .controlSize(.small)

            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.green.opacity(0.12))
        .cornerRadius(8)
    }

    // MARK: - Footer Action Bar

    private var footerControlBar: some View {
        HStack {
            HStack(spacing: 6) {
                Image(systemName: "menubar.rectangle")
                    .foregroundColor(.secondary)
                Text("Always accessible from the top Menu Bar & Dock icon when minimized")
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
            }

            Spacer()

            if recorder.isRecording {
                Button {
                    Task { await recorder.stopRecording() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "stop.fill")
                        Text("Stop Recording")
                            .font(.system(size: 13.5, weight: .bold))
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .keyboardShortcut("r", modifiers: [.command, .shift])
            } else {
                Button {
                    Task { await recorder.startRecording() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "record.circle.fill")
                        Text(recorder.isPreparing ? "Starting..." : "Start Recording")
                            .font(.system(size: 13.5, weight: .bold))
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(recorder.isPreparing)
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color(NSColor.controlBackgroundColor))
    }

    // MARK: - Helpers

    private func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Select Output Folder"
        if panel.runModal() == .OK, let url = panel.url {
            recorder.outputDirectory = url
        }
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        return String(format: "%02d:%02d:%02d", hrs, mins, secs)
    }
}
