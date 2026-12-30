<!-- Verified 2026-12-29; repository has no commits yet. -->

# Boresh

Mac app that turns a full-length video and its timed transcript (`mm:ss text`)
into ~60 second vertical shorts. Swift 6 + SwiftUI, macOS 15+. Plan and
milestones are in `README.md`; planning documents go in `_bmad-output/`.

## Design

- Changing UI: colours follow the Google Stitch design system "Obsidian Gold
  Editorial" and live in `Sources/Theme.swift`. Screens are in Stitch project
  `16637900256046097126`. New screens are designed in Stitch and approved first.

## Policy

- Agents write the feature code; the owner reviews and tries the result.
- Do not add third-party dependencies without approval; use Apple frameworks.
  Approved: the `yt-dlp` command-line tool (Homebrew), for YouTube links.
- Never commit videos or real subtitle files.
- Keep App Sandbox off: the app has to launch the `codex` CLI.

## Running and verifying

- Never edit `Boresh.xcodeproj`, it is generated and ignored by git. Change
  `project.yml` and run `xcodegen`.
- Run `xcodegen` after adding, removing or renaming a source file.
- Verify a change builds:
  `xcodegen -q && xcodebuild -project Boresh.xcodeproj -scheme Boresh -derivedDataPath build -quiet build`
- Test: `xcodegen -q && xcodebuild -project Boresh.xcodeproj -scheme Boresh -derivedDataPath build test`
- Two tests skip unless set: `TEST_RUNNER_BORESH_SAMPLE_VIDEO=<mp4 path>` (export)
  and `TEST_RUNNER_BORESH_LIVE_CODEX=1` (calls Codex, uses quota).

## Known pitfalls

- `.gitignore` excludes `*.srt` and `*.vtt` everywhere, so subtitle test
  fixtures are silently left out of commits. Add them with `git add -f`.
