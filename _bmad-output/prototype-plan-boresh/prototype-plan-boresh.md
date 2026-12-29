---
title: "Boresh prototype"
template: prototype-plan
status: final
created: "2026-12-29"
updated: "2026-12-29"
sources:
  - ../../README.md
  - ../../AGENTS.md
  - ../../build/clips.json
---

# Boresh prototype

## Ask and goal
Build a Mac app that takes a full-length video and its timed transcript, uses
the local `codex` CLI to pick good parts from the text, and produces ~60 second
vertical shorts for YouTube and Instagram. The videos are Persian talk about
programming and AI.

**Question to answer:** does this turn one full video into shorts worth posting
with little manual work?

**Drop it if:** fewer than 2 of the proposed clips from a video are worth
posting.

## Where to build
`/Users/mansour/Dev/Personal/Boresh`, branch `main`.

## Platform and technology
Mac (macOS 15+), Swift 6 and SwiftUI, AVFoundation for preview and export,
`codex` CLI for picking clips, no third-party dependencies.

## Validation
**Clip picking: passed (2026-12-29).** One real transcript gave 4 proposed
clips of 55 to 63 seconds; the owner judged 2 or more worth posting.

Next, the owner judges the exported vertical videos from the app the same way.

## Decisions
- Build from scratch instead of forking an existing clipper.
- Agents write the code (changed 2026-12-29; earlier the owner was to write it).
- Reuse `experiments/clip-pick/` (prompt and schema) in the app; it passed.
- The tested input is not SRT: each line is a start time and text
  (`23:32 ...`). Read this format first; a cue ends where the next one starts.
- The prototype covers loading the files, picking clips, previewing
  them and exporting vertical video.
- Export keeps the whole frame on a blurred background. Burned-in
  Persian captions, face-aware cropping and SRT/VTT support come later.

## Build
This is a prototype, to build autonomously with `bmad-agent-dev` (`auto` mode).
It may fake or skip styling, settings and error handling beyond a clear failure
message. Review depth: `quick`.

Order:
1. Parse the transcript.
2. Call `codex exec` with the prompt and schema; decode the JSON.
3. List the clips and preview each with `AVPlayer`.
4. Export 1080x1920 MP4.
