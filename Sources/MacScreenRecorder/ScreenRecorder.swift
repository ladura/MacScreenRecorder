import Foundation
import AppKit
import ScreenCaptureKit
import AVFoundation
import CoreMedia
import CoreVideo
import VideoToolbox

enum CaptureMode: String, CaseIterable, Identifiable {
    case window = "Browser / App Window"
    case region = "Custom Screen Region"
    case display = "Full Display"

    var id: String { rawValue }
}

enum RegionAspectRatio: String, CaseIterable, Identifiable {
    case free = "Freeform"
    case ratio16x9 = "16:9"
    case ratio9x16 = "9:16"
    case ratio4x3 = "4:3"
    case ratio1x1 = "1:1"
    case ratio21x9 = "21:9"

    var id: String { rawValue }

    var aspectValue: CGFloat? {
        switch self {
        case .free:      return nil
        case .ratio16x9: return 16.0 / 9.0
        case .ratio9x16: return 9.0 / 16.0
        case .ratio4x3:  return 4.0 / 3.0
        case .ratio1x1:  return 1.0
        case .ratio21x9: return 21.0 / 9.0
        }
    }
}

enum OutputResolutionPreset: String, CaseIterable, Identifiable {
    case uhd4K = "4K UHD (3840 × 2160)"
    case nativeRetina = "Native Source Retina"
    case qhd1440p = "QHD 1440p (2560 × 1440)"
    case fhd1080p = "Full HD 1080p (1920 × 1080)"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .uhd4K:        return "4K UHD"
        case .nativeRetina: return "Retina"
        case .qhd1440p:     return "1440p"
        case .fhd1080p:     return "1080p"
        }
    }
}

enum VideoCodecChoice: String, CaseIterable, Identifiable {
    case hevc = "HEVC / H.265 (Hardware 4K Recommended)"
    case h264 = "H.264 / AVC (Maximum Compatibility)"

    var id: String { rawValue }

    var avCodec: AVVideoCodecType {
        switch self {
        case .hevc: return .hevc
        case .h264: return .h264
        }
    }
}

enum BitratePreset: String, CaseIterable, Identifiable {
    case standard = "Standard (35 Mbps)"
    case high4K = "High 4K60 (65 Mbps)"
    case ultra4K = "Ultra 4K60 (100 Mbps)"

    var id: String { rawValue }

    var bitsPerSecond: Int {
        switch self {
        case .standard: return 35_000_000
        case .high4K:   return 65_000_000
        case .ultra4K:  return 100_000_000
        }
    }
}

@MainActor
final class ScreenRecorder: NSObject, ObservableObject {
    // MARK: - Published UI State
    @Published var isRecording: Bool = false
    @Published var isPreparing: Bool = false
    @Published var statusMessage: String = "Ready to record 4K 60p video & system audio"
    @Published var errorMessage: String?

    @Published var availableDisplays: [SCDisplay] = []
    @Published var availableWindows: [SCWindow] = []

    @Published var captureMode: CaptureMode = .window
    @Published var selectedDisplay: SCDisplay?
    @Published var selectedWindow: SCWindow?
    @Published var customRegion: CGRect = CGRect(x: 140, y: 120, width: 1280, height: 720) {
        didSet {
            saveRegionToDefaults()
            if isHighlightingSavedRegion {
                regionSelector.showPersistentHighlight(region: customRegion, on: targetNSScreen())
            }
        }
    }
    @Published var regionAspectRatio: RegionAspectRatio = .free {
        didSet {
            UserDefaults.standard.set(regionAspectRatio.rawValue, forKey: "SavedRegionAspectRatio")
        }
    }
    @Published var hasSavedCustomRegion: Bool = false
    @Published var isHighlightingSavedRegion: Bool = false

    // 4K 60p Configuration Defaults
    @Published var resolutionPreset: OutputResolutionPreset = .uhd4K
    @Published var frameRate: Int = 60
    @Published var videoCodec: VideoCodecChoice = .hevc
    @Published var bitratePreset: BitratePreset = .high4K

    @Published var captureSystemAudio: Bool = true
    @Published var hideCursor: Bool = true
    @Published var autoMinimizeOnRecord: Bool = true
    @Published var outputDirectory: URL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Movies")

    // Live Recording Telemetry
    @Published var elapsedSeconds: TimeInterval = 0
    @Published var liveFPS: Double = 0
    @Published var activeCaptureDimensions: String = "3840 × 2160"
    @Published var recordedFramesCount: Int = 0
    @Published var lastSavedFileURL: URL?

    // MARK: - Internal Capture State
    private var stream: SCStream?
    private var streamOutput: CaptureStreamOutput?
    private let mediaQueue = DispatchQueue(label: "com.local.MacScreenRecorder.MediaQueue", qos: .userInteractive)
    private var uiTimer: Timer?
    private var recordingStartDate: Date?
    private let regionSelector = RegionSelectorController()
    private var activationObserver: NSObjectProtocol?

    override init() {
        super.init()
        loadSavedRegionFromDefaults()
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                if !self.isRecording {
                    await self.refreshShareableContent(silentIfAlreadyAuthorized: true)
                }
            }
        }
        Task {
            await refreshShareableContent()
        }
    }

    // MARK: - Content Enumeration & Permission Handling

    func refreshShareableContent(silentIfAlreadyAuthorized: Bool = false) async {
        if silentIfAlreadyAuthorized && errorMessage == nil && !availableDisplays.isEmpty {
            // Still refresh window list quietly without resetting status text
            if let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) {
                applyShareableContent(content)
            }
            return
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            applyShareableContent(content)
            self.errorMessage = nil
            if !isRecording {
                self.statusMessage = "Ready to record 4K 60p video & system audio"
            }
        } catch {
            let nsErr = error as NSError
            self.errorMessage = "macOS blocked Screen Capture (Error \(nsErr.code)). If you already enabled MacScreenRecorder in System Settings, click 'Reset Stale Permission' below to clear the old build signature, then allow access."
            self.statusMessage = "Waiting for Screen Recording permission"
        }
    }

    private func applyShareableContent(_ content: SCShareableContent) {
        self.availableDisplays = content.displays

        // Prioritize browser windows and media players at the top of the list
        let browserApps = ["Safari", "Google Chrome", "Arc", "Firefox", "Brave Browser", "Microsoft Edge", "Opera", "Vivaldi"]
        let filteredWindows = content.windows.filter { win in
            guard let app = win.owningApplication else { return false }
            guard app.bundleIdentifier != Bundle.main.bundleIdentifier else { return false }
            guard win.frame.width >= 200 && win.frame.height >= 150 else { return false }
            guard let title = win.title, !title.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
            return true
        }.sorted { a, b in
            let aName = a.owningApplication?.applicationName ?? ""
            let bName = b.owningApplication?.applicationName ?? ""
            let aTitle = a.title ?? ""
            let bTitle = b.title ?? ""

            let aIsYouTube = aTitle.localizedCaseInsensitiveContains("YouTube")
            let bIsYouTube = bTitle.localizedCaseInsensitiveContains("YouTube")
            if aIsYouTube != bIsYouTube { return aIsYouTube }

            let aIsBrowser = browserApps.contains(where: { aName.localizedCaseInsensitiveContains($0) })
            let bIsBrowser = browserApps.contains(where: { bName.localizedCaseInsensitiveContains($0) })
            if aIsBrowser != bIsBrowser { return aIsBrowser }

            return aName < bName
        }

        self.availableWindows = filteredWindows

        if selectedDisplay == nil {
            selectedDisplay = content.displays.first
        }
        if selectedWindow == nil || !filteredWindows.contains(where: { $0.windowID == selectedWindow?.windowID }) {
            selectedWindow = filteredWindows.first
        }
    }

    /// Clears stale TCC cdhash entries caused by rebuilding/reinstalling the app and re-triggers the native macOS permission prompt.
    func resetAndRequestPermission() async {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.local.MacScreenRecorder"
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        proc.arguments = ["reset", "ScreenCapture", bundleID]
        try? proc.run()
        proc.waitUntilExit()

        _ = CGRequestScreenCaptureAccess()
        try? await Task.sleep(nanoseconds: 400_000_000)
        await refreshShareableContent()
    }

    private func targetNSScreen() -> NSScreen? {
        if let displayID = selectedDisplay?.displayID {
            return NSScreen.screens.first { screen in
                (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == displayID
            }
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func loadSavedRegionFromDefaults() {
        let defaults = UserDefaults.standard
        if let ratioRaw = defaults.string(forKey: "SavedRegionAspectRatio"),
           let savedRatio = RegionAspectRatio(rawValue: ratioRaw) {
            self.regionAspectRatio = savedRatio
        }
        if defaults.bool(forKey: "HasSavedCustomRegion") {
            let x = defaults.double(forKey: "SavedCustomRegionX")
            let y = defaults.double(forKey: "SavedCustomRegionY")
            let w = defaults.double(forKey: "SavedCustomRegionW")
            let h = defaults.double(forKey: "SavedCustomRegionH")
            if w >= 64 && h >= 64 {
                self.hasSavedCustomRegion = true
                self.customRegion = CGRect(x: x, y: y, width: w, height: h)
            }
        }
    }

    private func saveRegionToDefaults() {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: "HasSavedCustomRegion")
        defaults.set(Double(customRegion.origin.x), forKey: "SavedCustomRegionX")
        defaults.set(Double(customRegion.origin.y), forKey: "SavedCustomRegionY")
        defaults.set(Double(customRegion.size.width), forKey: "SavedCustomRegionW")
        defaults.set(Double(customRegion.size.height), forKey: "SavedCustomRegionH")
        hasSavedCustomRegion = true
    }

    func applyAspectRatioPreset(_ preset: RegionAspectRatio) {
        regionAspectRatio = preset
        guard let ratio = preset.aspectValue else { return }
        let currentWidth = max(160, customRegion.width)
        let newHeight = max(90, (currentWidth / ratio).rounded())
        customRegion = CGRect(
            x: customRegion.origin.x,
            y: customRegion.origin.y,
            width: currentWidth,
            height: newHeight
        )
    }

    func toggleSavedRegionHighlight() {
        if isHighlightingSavedRegion {
            regionSelector.hidePersistentHighlight()
            isHighlightingSavedRegion = false
        } else {
            regionSelector.showPersistentHighlight(region: customRegion, on: targetNSScreen())
            isHighlightingSavedRegion = true
        }
    }

    func selectInteractiveRegion() {
        let wasHighlighting = isHighlightingSavedRegion
        if wasHighlighting {
            regionSelector.hidePersistentHighlight()
            isHighlightingSavedRegion = false
        }

        let targetScreen = targetNSScreen()

        regionSelector.beginSelection(
            on: targetScreen,
            initialRegion: customRegion,
            initialAspectRatio: regionAspectRatio
        ) { [weak self] rect, chosenAspect, screen in
            guard let self = self else { return }
            Task { @MainActor in
                self.regionAspectRatio = chosenAspect
                self.customRegion = rect
                self.captureMode = .region
                if let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                   let matchedDisplay = self.availableDisplays.first(where: { $0.displayID == screenNumber }) {
                    self.selectedDisplay = matchedDisplay
                }
                self.statusMessage = "Selected region: \(Int(rect.width))×\(Int(rect.height)) pt (\(chosenAspect.rawValue))"
                // Briefly flash or keep highlight if user had highlight active
                if wasHighlighting {
                    self.toggleSavedRegionHighlight()
                }
            }
        }
    }

    // MARK: - Output Dimensions Computation (Even dimensions required by hardware encoders)

    private func computeOutputSize(sourcePointSize: CGSize, backingScale: CGFloat) -> (width: Int, height: Int) {
        let srcW = max(1.0, sourcePointSize.width)
        let srcH = max(1.0, sourcePointSize.height)
        let aspect = srcW / srcH

        let rawWidth: CGFloat
        let rawHeight: CGFloat

        let targetLongEdge: CGFloat? = {
            switch resolutionPreset {
            case .uhd4K:        return 3840
            case .qhd1440p:     return 2560
            case .fhd1080p:     return 1920
            case .nativeRetina: return nil
            }
        }()

        if let maxEdge = targetLongEdge {
            if aspect >= 1.0 {
                rawWidth = maxEdge
                rawHeight = (maxEdge / aspect).rounded()
            } else {
                rawHeight = maxEdge
                rawWidth = (maxEdge * aspect).rounded()
            }
        } else {
            rawWidth = srcW * backingScale
            rawHeight = srcH * backingScale
        }

        // Hardware H.264/HEVC encoders require even pixel dimensions
        let evenWidth = max(64, Int(rawWidth) & ~1)
        let evenHeight = max(64, Int(rawHeight) & ~1)
        return (evenWidth, evenHeight)
    }

    // MARK: - Start / Stop Recording

    func startRecording() async {
        guard !isRecording && !isPreparing else { return }
        if isHighlightingSavedRegion {
            regionSelector.hidePersistentHighlight()
            isHighlightingSavedRegion = false
        }
        isPreparing = true
        errorMessage = nil

        do {
            await refreshShareableContent()

            let filter: SCContentFilter
            let sourcePointSize: CGSize
            var backingScale: CGFloat = NSScreen.main?.backingScaleFactor ?? 2.0

            switch captureMode {
            case .window:
                guard let window = selectedWindow else {
                    throw NSError(domain: "MacScreenRecorder", code: 1, userInfo: [NSLocalizedDescriptionKey: "Please select a browser or app window to record."])
                }
                filter = SCContentFilter(desktopIndependentWindow: window)
                sourcePointSize = window.frame.size
                if #available(macOS 14.0, *) {
                    backingScale = CGFloat(filter.pointPixelScale)
                }

            case .region:
                guard let display = selectedDisplay ?? availableDisplays.first else {
                    throw NSError(domain: "MacScreenRecorder", code: 2, userInfo: [NSLocalizedDescriptionKey: "No display available for region recording."])
                }
                let selfApps = availableWindows.compactMap { $0.owningApplication }.filter {
                    $0.bundleIdentifier == Bundle.main.bundleIdentifier
                }
                filter = SCContentFilter(display: display, excludingApplications: selfApps, exceptingWindows: [])
                sourcePointSize = customRegion.size
                if #available(macOS 14.0, *) {
                    backingScale = CGFloat(filter.pointPixelScale)
                }

            case .display:
                guard let display = selectedDisplay ?? availableDisplays.first else {
                    throw NSError(domain: "MacScreenRecorder", code: 3, userInfo: [NSLocalizedDescriptionKey: "Please select a display to record."])
                }
                filter = SCContentFilter(display: display, excludingWindows: [])
                sourcePointSize = CGSize(width: display.width, height: display.height)
                if #available(macOS 14.0, *) {
                    backingScale = CGFloat(filter.pointPixelScale)
                }
            }

            let (outWidth, outHeight) = computeOutputSize(sourcePointSize: sourcePointSize, backingScale: backingScale)
            self.activeCaptureDimensions = "\(outWidth) × \(outHeight)"

            let config = SCStreamConfiguration()
            config.width = outWidth
            config.height = outHeight
            config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(frameRate))
            config.queueDepth = 8
            config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            config.colorSpaceName = CGColorSpace.itur_709
            config.showsCursor = !hideCursor
            config.scalesToFit = true

            if captureMode == .region {
                config.sourceRect = customRegion
            }

            config.capturesAudio = captureSystemAudio
            config.sampleRate = 48_000
            config.channelCount = 2
            config.excludesCurrentProcessAudio = true

            // Prepare output file
            try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let timestamp = formatter.string(from: Date())
            let fileURL = outputDirectory.appendingPathComponent("YouTube_4K60_\(timestamp).mp4")

            let outputHandler = try CaptureStreamOutput(
                outputURL: fileURL,
                width: outWidth,
                height: outHeight,
                fps: frameRate,
                codec: videoCodec.avCodec,
                bitrate: bitratePreset.bitsPerSecond,
                recordAudio: captureSystemAudio
            )

            let newStream = SCStream(filter: filter, configuration: config, delegate: outputHandler)
            try newStream.addStreamOutput(outputHandler, type: .screen, sampleHandlerQueue: mediaQueue)
            if captureSystemAudio {
                try newStream.addStreamOutput(outputHandler, type: .audio, sampleHandlerQueue: mediaQueue)
            }

            try await newStream.startCapture()

            self.streamOutput = outputHandler
            self.stream = newStream
            self.isRecording = true
            self.isPreparing = false
            self.recordingStartDate = Date()
            self.elapsedSeconds = 0
            self.recordedFramesCount = 0
            self.liveFPS = Double(frameRate)
            self.statusMessage = "Recording \(outWidth)×\(outHeight) @ \(frameRate)p (\(videoCodec == .hevc ? "HEVC" : "H.264"))"

            if autoMinimizeOnRecord {
                AppWindowManager.shared.minimizeToTaskBar()
            }

            startUITimer()
        } catch {
            self.isPreparing = false
            self.isRecording = false
            self.errorMessage = "Failed to start recording: \(error.localizedDescription)"
            self.statusMessage = "Recording failed to start"
        }
    }

    func stopRecording() async {
        guard isRecording else { return }
        stopUITimer()
        statusMessage = "Finalizing 4K MP4 file..."

        let activeStream = self.stream
        let activeOutput = self.streamOutput
        self.stream = nil
        self.streamOutput = nil
        self.isRecording = false

        if let activeStream {
            try? await activeStream.stopCapture()
        }

        if let activeOutput {
            do {
                let savedURL = try await activeOutput.finishWriting()
                self.lastSavedFileURL = savedURL
                self.statusMessage = "Saved \(savedURL.lastPathComponent)"
            } catch {
                self.errorMessage = "Error saving video: \(error.localizedDescription)"
                self.statusMessage = "Failed to finalize recording"
            }
        }
    }

    private func startUITimer() {
        stopUITimer()
        uiTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                if let start = self.recordingStartDate {
                    self.elapsedSeconds = Date().timeIntervalSince(start)
                }
                if let output = self.streamOutput {
                    let stats = output.currentStats()
                    self.recordedFramesCount = stats.frames
                    self.liveFPS = stats.fps
                }
            }
        }
    }

    private func stopUITimer() {
        uiTimer?.invalidate()
        uiTimer = nil
    }
}

// MARK: - High-Performance Real-Time AVAssetWriter Pipeline

final class CaptureStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate {
    private let assetWriter: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let audioInput: AVAssetWriterInput?
    private let outputURL: URL

    private var sessionStarted = false
    private var isFinishing = false
    private var frameCount: Int = 0
    private var fpsWindowStart: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
    private var fpsWindowFrames: Int = 0
    private var measuredFPS: Double = 0
    private let statsLock = NSLock()

    init(
        outputURL: URL,
        width: Int,
        height: Int,
        fps: Int,
        codec: AVVideoCodecType,
        bitrate: Int,
        recordAudio: Bool
    ) throws {
        self.outputURL = outputURL
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        self.assetWriter = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)

        var compressionProps: [String: Any] = [
            AVVideoAverageBitRateKey: bitrate,
            AVVideoExpectedSourceFrameRateKey: fps,
            AVVideoMaxKeyFrameIntervalKey: fps * 2,
            AVVideoAllowFrameReorderingKey: false
        ]
        if codec == .hevc {
            compressionProps[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main_AutoLevel as String
        } else {
            compressionProps[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
        }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: compressionProps
        ]

        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vInput.expectsMediaDataInRealTime = true
        guard assetWriter.canAdd(vInput) else {
            throw NSError(domain: "MacScreenRecorder", code: 10, userInfo: [NSLocalizedDescriptionKey: "Cannot add 4K video input to AVAssetWriter."])
        }
        assetWriter.add(vInput)
        self.videoInput = vInput

        if recordAudio {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 320_000
            ]
            let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            aInput.expectsMediaDataInRealTime = true
            if assetWriter.canAdd(aInput) {
                assetWriter.add(aInput)
                self.audioInput = aInput
            } else {
                self.audioInput = nil
            }
        } else {
            self.audioInput = nil
        }

        super.init()

        guard assetWriter.startWriting() else {
            throw assetWriter.error ?? NSError(domain: "MacScreenRecorder", code: 11, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed to start writing."])
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard CMSampleBufferDataIsReady(sampleBuffer), !isFinishing else { return }

        switch type {
        case .screen:
            guard isValidVideoFrame(sampleBuffer) else { return }

            if !sessionStarted {
                let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                assetWriter.startSession(atSourceTime: pts)
                sessionStarted = true
                fpsWindowStart = CFAbsoluteTimeGetCurrent()
            }

            if videoInput.isReadyForMoreMediaData {
                if videoInput.append(sampleBuffer) {
                    recordFrameTick()
                }
            }

        case .audio:
            guard sessionStarted, let audioInput = audioInput, audioInput.isReadyForMoreMediaData else { return }
            _ = audioInput.append(sampleBuffer)

        default:
            break
        }
    }

    private func isValidVideoFrame(_ sampleBuffer: CMSampleBuffer) -> Bool {
        guard let attachmentsArray = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let attachments = attachmentsArray.first,
              let rawStatus = attachments[.status] as? Int,
              let status = SCFrameStatus(rawValue: rawStatus) else {
            return false
        }
        return status == .complete && CMSampleBufferGetImageBuffer(sampleBuffer) != nil
    }

    private func recordFrameTick() {
        statsLock.lock()
        frameCount += 1
        fpsWindowFrames += 1
        let now = CFAbsoluteTimeGetCurrent()
        let elapsed = now - fpsWindowStart
        if elapsed >= 0.5 {
            measuredFPS = Double(fpsWindowFrames) / elapsed
            fpsWindowFrames = 0
            fpsWindowStart = now
        }
        statsLock.unlock()
    }

    func currentStats() -> (frames: Int, fps: Double) {
        statsLock.lock()
        defer { statsLock.unlock() }
        return (frameCount, measuredFPS)
    }

    func finishWriting() async throws -> URL {
        isFinishing = true
        guard sessionStarted else {
            assetWriter.cancelWriting()
            throw NSError(domain: "MacScreenRecorder", code: 12, userInfo: [NSLocalizedDescriptionKey: "No video frames were captured. Make sure the target window is visible and not minimized."])
        }

        videoInput.markAsFinished()
        audioInput?.markAsFinished()

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            assetWriter.finishWriting {
                continuation.resume()
            }
        }

        if let error = assetWriter.error {
            throw error
        }
        return outputURL
    }
}
