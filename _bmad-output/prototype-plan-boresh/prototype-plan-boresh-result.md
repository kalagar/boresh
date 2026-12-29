---
title: "Boresh prototype engine"
ticket: ""
source: "prototype-plan-boresh.md"
status: built
interactive: false
review: "low"
baseline_revision: "1c94ffdcb43b2bd7ee5daccd26a68040a1309412"
---

## Verification & AC Proof
| ID | Implementation | Executed test | Observed |
|---|---|---|---|
| Parse transcript | `Sources/Transcript.swift` | `testSeconds`, `testParseYouTubeStyleTranscript` | passed |
| Pick with Codex | `Sources/ClipPicker.swift` | `testPickWithRealCodex`, `testDecodeDropsClipsOutsideTheVideo` | passed |
| Export 1080x1920 | `Sources/VerticalExport.swift` | `testExportIsVerticalAndTrimmed`, one frame viewed | passed |
| List and preview | `Sources/ContentView.swift`, `Sources/AppModel.swift` | app run with sample data: selected a clip, pressed play | playhead advanced |
| Match Stitch design | `Sources/ContentView.swift`, `Sources/Theme.swift` | window screenshot compared | layout and colours match; differences below |
| File pickers, save panel, Find Clips button in the window | `Sources/AppModel.swift` | none | NOT VERIFIED |

Differences from the design: native traffic lights sit higher and use system
colours; SF Symbols and the system font replace Material Symbols and Inter.
The design has no empty, busy or error state; those are unreviewed.

## Review
Level `low`, two inline passes. One dead guard removed. No other confirmed defect.

## Follow-up (2026-12-29)
Owner (on a voice call) would post at least three clips, and asked for a
posting priority. Added to the prompt and schema; clips are listed by it.
