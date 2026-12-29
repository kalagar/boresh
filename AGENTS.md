<!-- Verified 2026-12-29; repository has no commits yet. -->

# Boresh

Mac app that turns a full-length video and its timed subtitle file (SRT/VTT)
into ~60 second vertical shorts. Swift 6 + SwiftUI, macOS 15+. Plan and
milestones are in `README.md`; planning documents go in `_bmad-output/`.

## Policy

- The owner writes the feature code. Explain, review and debug; edit source
  files only when asked.
- Do not add third-party dependencies without approval; use Apple frameworks.
- Never commit videos or real subtitle files.
- Keep App Sandbox off: the app has to launch the `codex` CLI.

## Running and verifying

- Never edit `Boresh.xcodeproj`, it is generated and ignored by git. Change
  `project.yml` and run `xcodegen`.
- Run `xcodegen` after adding, removing or renaming a source file.
- Verify a change builds:
  `xcodegen -q && xcodebuild -project Boresh.xcodeproj -scheme Boresh -derivedDataPath build -quiet build`
- There is no test target yet.

## Known pitfalls

- `.gitignore` excludes `*.srt` and `*.vtt` everywhere, so subtitle test
  fixtures are silently left out of commits. Add them with `git add -f`.
