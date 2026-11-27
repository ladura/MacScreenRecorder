# MacScreenRecorder — 4K 60p YouTube & Screen Recorder

A native macOS application built with **SwiftUI**, **ScreenCaptureKit**, and **AVAssetWriter / VideoToolbox** for zero-copy GPU capture of **4K UHD (`3840 × 2160`) @ 60 FPS** video and **48 kHz / 320 kbps stereo system audio**.

## Features
- **3 Capture Modes**:
  1. **Browser / App Window**: Directly select the browser window playing YouTube (automatically prioritizes windows with "YouTube" in the title or major browsers).
  2. **Custom Screen Region**: Drag an interactive selection box (with a **16:9 aspect ratio lock**) right over the YouTube video player on screen.
  3. **Full Display**: Record an entire monitor at 4K 60p or native Retina resolution.
- **True 4K 60p Pipeline**:
  - `SCStreamConfiguration` locked to `1/60s` (`60 FPS`) with `queueDepth = 8` and `NV12` bi-planar hardware pixel format.
  - Hardware-accelerated **HEVC (H.265)** or **H.264** encoding with selectable bitrate presets up to **100 Mbps**.
- **Direct System Audio**: Captures desktop/browser audio cleanly via `ScreenCaptureKit` without needing third-party virtual audio drivers (like BlackHole).

## Build & Run

```bash
./build_app.sh
open MacScreenRecorder.app
```

> **Note**: On first launch, grant **MacScreenRecorder** permission in **System Settings > Privacy & Security > Screen & System Audio Recording**, then click **Refresh Windows** in the app.
