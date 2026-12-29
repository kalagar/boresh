# Boresh (برش)

Mac app that turns a full-length video and its timed subtitle file into
~60 second vertical shorts for YouTube and Instagram.

## Stack
Swift 6 + SwiftUI, AVFoundation for preview and export (hardware encoding),
Vision for face-aware cropping later, the local `codex` CLI for picking clips.
No third-party dependencies. AVFoundation does not read MKV/WebM.

## Run
    xcodegen && open Boresh.xcodeproj

## Milestones
1. Pick a video and an SRT/VTT file; parse cues into (start, end, text).
2. Send numbered cues to `codex exec --output-schema`; get back line ranges of 45-60 s.
3. List the clips and preview each with AVPlayer.
4. Export 1080x1920 MP4 (blurred background first).
5. Burn in captions (check right-to-left text).
6. Face-aware crop with Vision.
