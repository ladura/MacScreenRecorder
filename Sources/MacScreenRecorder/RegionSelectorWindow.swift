import AppKit
import SwiftUI

/// Interactive full-screen overlay that lets the user drag a selection rectangle
/// directly over a YouTube video player on screen, choose aspect ratio presets,
/// and see/reuse their previously selected area.
final class RegionSelectorController {
    private var overlayWindow: NSWindow?
    private var highlightWindow: NSWindow?

    func beginSelection(
        on screen: NSScreen? = nil,
        initialRegion: CGRect,
        initialAspectRatio: RegionAspectRatio,
        completion: @escaping (CGRect, RegionAspectRatio, NSScreen) -> Void
    ) {
        guard let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first else { return }

        let window = KeyableOverlayWindow(
            contentRect: targetScreen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: targetScreen
        )
        window.level = .statusBar + 1
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let clampedInitial = clampDisplayRect(initialRegion, screenSize: targetScreen.frame.size)

        let view = RegionOverlayView(
            screenSize: targetScreen.frame.size,
            initialDisplayRect: clampedInitial,
            initialAspect: initialAspectRatio,
            onConfirm: { [weak self] selectedDisplayLocalRect, chosenAspect in
                self?.closeOverlay()
                let finalRect = CGRect(
                    x: max(0, selectedDisplayLocalRect.origin.x.rounded()),
                    y: max(0, selectedDisplayLocalRect.origin.y.rounded()),
                    width: max(64, selectedDisplayLocalRect.width.rounded()),
                    height: max(64, selectedDisplayLocalRect.height.rounded())
                )
                completion(finalRect, chosenAspect, targetScreen)
            },
            onCancel: { [weak self] in
                self?.closeOverlay()
            }
        )

        window.contentView = NSHostingView(rootView: view)
        self.overlayWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func closeOverlay() {
        overlayWindow?.orderOut(nil)
        overlayWindow = nil
    }

    // MARK: - Click-Through Persistent Highlight on Screen

    func showPersistentHighlight(region: CGRect, on screen: NSScreen? = nil) {
        hidePersistentHighlight()
        guard let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first else { return }

        let window = NSWindow(
            contentRect: targetScreen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: targetScreen
        )
        window.level = .floating
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let clamped = clampDisplayRect(region, screenSize: targetScreen.frame.size)
        window.contentView = NSHostingView(
            rootView: PersistentRegionHighlightView(region: clamped)
        )
        window.orderFrontRegardless()
        self.highlightWindow = window
    }

    func hidePersistentHighlight() {
        highlightWindow?.orderOut(nil)
        highlightWindow = nil
    }

    private func clampDisplayRect(_ rect: CGRect, screenSize: CGSize) -> CGRect {
        let w = min(max(64, rect.width), screenSize.width)
        let h = min(max(64, rect.height), screenSize.height)
        let x = min(max(0, rect.origin.x), max(0, screenSize.width - w))
        let y = min(max(0, rect.origin.y), max(0, screenSize.height - h))
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

private final class KeyableOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape key
            orderOut(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}

// MARK: - Click-Through Highlight Border View

private struct PersistentRegionHighlightView: View {
    let region: CGRect

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear

            Rectangle()
                .fill(Color.cyan.opacity(0.04))
                .frame(width: region.width, height: region.height)
                .overlay(
                    Rectangle()
                        .strokeBorder(style: StrokeStyle(lineWidth: 2.5, dash: [8, 5]))
                        .foregroundColor(.cyan)
                )
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        Image(systemName: "viewfinder")
                        Text("Saved Recording Area: \(Int(region.width)) × \(Int(region.height)) pt")
                    }
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.82))
                    .foregroundColor(.cyan)
                    .cornerRadius(6)
                    .offset(y: region.origin.y >= 32 ? -28 : 6)
                }
                .position(x: region.midX, y: region.midY)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Interactive Selection Overlay View

private struct RegionOverlayView: View {
    let screenSize: CGSize
    let initialDisplayRect: CGRect
    let onConfirm: (CGRect, RegionAspectRatio) -> Void
    let onCancel: () -> Void

    @State private var selectedAspect: RegionAspectRatio
    @State private var highlightedRect: CGRect
    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?

    init(
        screenSize: CGSize,
        initialDisplayRect: CGRect,
        initialAspect: RegionAspectRatio,
        onConfirm: @escaping (CGRect, RegionAspectRatio) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.screenSize = screenSize
        self.initialDisplayRect = initialDisplayRect
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _selectedAspect = State(initialValue: initialAspect)
        _highlightedRect = State(initialValue: initialDisplayRect)
    }

    private var activeDraggingRect: CGRect? {
        guard let start = dragStart, let current = dragCurrent else { return nil }
        let rawWidth = abs(current.x - start.x)
        let rawHeight = abs(current.y - start.y)

        let finalWidth: CGFloat
        let finalHeight: CGFloat

        if let ratio = selectedAspect.aspectValue {
            finalWidth = rawWidth
            finalHeight = (rawWidth / ratio).rounded()
        } else {
            finalWidth = rawWidth
            finalHeight = rawHeight
        }

        let originX = current.x >= start.x ? start.x : (start.x - finalWidth)
        let originY = current.y >= start.y ? start.y : (start.y - finalHeight)

        return CGRect(x: max(0, originX), y: max(0, originY), width: finalWidth, height: finalHeight)
    }

    private var currentPreviewRect: CGRect {
        activeDraggingRect ?? highlightedRect
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()

            // When dragging a new rectangle, keep a subtle ghost outline of the last saved area for reference
            if activeDraggingRect != nil {
                Rectangle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .foregroundColor(.yellow.opacity(0.65))
                    .frame(width: initialDisplayRect.width, height: initialDisplayRect.height)
                    .overlay(alignment: .topLeading) {
                        Text("Previous Area (\(Int(initialDisplayRect.width))×\(Int(initialDisplayRect.height)))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.75))
                            .foregroundColor(.yellow)
                            .cornerRadius(4)
                            .offset(y: -22)
                    }
                    .position(x: initialDisplayRect.midX, y: initialDisplayRect.midY)
            }

            // Active / Highlighted selection box
            let rect = currentPreviewRect
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(width: rect.width, height: rect.height)
                .overlay(
                    Rectangle()
                        .strokeBorder(style: StrokeStyle(lineWidth: 2.5, dash: [7, 4]))
                        .foregroundColor(.cyan)
                )
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 8) {
                        Text(activeDraggingRect == nil ? "Last Saved Area:" : "New Selection:")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))
                        Text("\(Int(rect.width)) × \(Int(rect.height)) pt (\(selectedAspect.rawValue))")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(.cyan)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.88))
                    .cornerRadius(6)
                    .offset(y: rect.origin.y >= 36 ? -32 : 8)
                }
                .position(x: rect.midX, y: rect.midY)

            // Top Control Toolbar
            VStack(spacing: 10) {
                HStack(spacing: 14) {
                    Image(systemName: "viewfinder.rectangular")
                        .font(.title2)
                        .foregroundColor(.cyan)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Drag on screen to select a new area, or reuse your highlighted area")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                        Text("Aspect Ratio preset constrains new drags and can resize your saved area")
                            .font(.system(size: 11))
                            .foregroundColor(.white.opacity(0.7))
                    }

                    Divider()
                        .frame(height: 24)

                    // Aspect Ratio Preset Picker
                    HStack(spacing: 6) {
                        Text("Aspect:")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.white.opacity(0.85))

                        ForEach(RegionAspectRatio.allCases) { ratioChoice in
                            Button {
                                applyAspectChoice(ratioChoice)
                            } label: {
                                Text(ratioChoice.rawValue)
                                    .font(.system(size: 11.5, weight: selectedAspect == ratioChoice ? .bold : .medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(selectedAspect == ratioChoice ? Color.cyan : Color.white.opacity(0.14))
                                    .foregroundColor(selectedAspect == ratioChoice ? .black : .white)
                                    .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider()
                        .frame(height: 24)

                    Button {
                        onConfirm(highlightedRect, selectedAspect)
                    } label: {
                        Label("Use Highlighted Area", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 12.5, weight: .bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)

                    Button("Cancel (Esc)") {
                        onCancel()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red.opacity(0.85))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial)
                .background(Color.black.opacity(0.78))
                .cornerRadius(12)
                .padding(.top, 36)

                Spacer()
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 5)
                .onChanged { value in
                    if dragStart == nil {
                        dragStart = value.startLocation
                    }
                    dragCurrent = value.location
                }
                .onEnded { _ in
                    if let rect = activeDraggingRect, rect.width >= 64, rect.height >= 48 {
                        highlightedRect = rect
                        onConfirm(rect, selectedAspect)
                    }
                    dragStart = nil
                    dragCurrent = nil
                }
        )
    }

    private func applyAspectChoice(_ choice: RegionAspectRatio) {
        selectedAspect = choice
        guard let ratio = choice.aspectValue else { return }

        // Resize the currently highlighted area around its center to preview the chosen aspect ratio immediately
        let center = CGPoint(x: highlightedRect.midX, y: highlightedRect.midY)
        var newWidth = max(160, min(highlightedRect.width, screenSize.width * 0.9))
        var newHeight = (newWidth / ratio).rounded()

        if newHeight > screenSize.height * 0.85 {
            newHeight = (screenSize.height * 0.85).rounded()
            newWidth = (newHeight * ratio).rounded()
        }

        let newX = min(max(0, (center.x - newWidth / 2).rounded()), max(0, screenSize.width - newWidth))
        let newY = min(max(0, (center.y - newHeight / 2).rounded()), max(0, screenSize.height - newHeight))
        highlightedRect = CGRect(x: newX, y: newY, width: newWidth, height: newHeight)
    }
}
