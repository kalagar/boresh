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
| List and preview | `Sources/ContentView.swift`, `Sources/AppModel.swift` | build only | NOT VERIFIED |

The window is a placeholder until the Google Stitch design is approved.

## Review
Level `low`, two inline passes. One dead guard removed. No other confirmed defect.
