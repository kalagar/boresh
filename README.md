![The Boresh splash: the app icon turns into the logo](docs/splash.gif)

**Boresh** (برش, "a cut") is a Mac app that turns a long video and its timed
transcript into ~60 second vertical shorts for YouTube and Instagram. It works
well with Persian and other right-to-left speech.

[Website](https://kalagar.github.io/boresh/)

![Main window](docs/screenshots/main.png)

## What it does

- Downloads a video and its captions from a YouTube link.
- Picks up to five clips with your local [`codex`](https://github.com/openai/codex)
  CLI and ranks them in the order to post.
- Suggests a title and description for each clip with `codex`, ready to copy.
- Draws a thumbnail for a clip with `codex` when you ask, ready to download.
- Previews each clip and exports it as a 1080×1920 MP4.
- Zooms from the whole frame to a full 9:16 crop, moves left or right, or
  follows your face.
- Burns in captions in one of twelve styles; drag a line in the preview to move just that one.
- Shows export progress, then plays the file or reveals it in Finder.

| Start | Export |
|---|---|
| ![Start screen](docs/screenshots/start.png) | ![Export](docs/screenshots/export.png) |

![Caption styles](docs/screenshots/captions.png)

The screenshots use sample data.

## Requirements

- macOS 15 or later, and Xcode with Swift 6
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- The `codex` CLI, installed and signed in
- For YouTube links only, [yt-dlp](https://github.com/yt-dlp/yt-dlp):
  `brew install yt-dlp`

## Install

There is no signed download yet, so the script builds the app on your Mac:

```bash
git clone https://github.com/kalagar/boresh.git
cd boresh
./install.sh
```

It puts Boresh in `/Applications`. Set `INSTALL_DIR` to use another folder.

## Update

Quit Boresh, then run this in the `boresh` folder:

```bash
git pull && ./install.sh
```

The app does not check for updates itself.

## YouTube links

Paste a link and press **Download**. The video (the best quality your Mac can read, up to 4K) and its
transcript are saved in `Movies/Boresh`.

When a video has dubs or several subtitles, you choose the audio and the
transcript before the download. Persian is preselected when there is a Persian
dub or Persian subtitles; otherwise the original audio and its own language. If
there are no captions, choose a transcript file yourself.

A local video with several audio tracks gets an **Audio** menu under the caption
options; the preview and the export use that track.

YouTube changes often: if downloads start failing, run `brew upgrade yt-dlp`.
YouTube's terms restrict downloading, so use it for videos you have the right to.

## Projects

Each video becomes a project once its clips are found, so you can come back and
export the others. Changes are saved as you make them. Projects start in
`Movies/Boresh/Projects`; **File → Move Project…** puts one anywhere you like.

Click the logo (or **File → All Projects**) to see every project. **File → Open
Project…** opens one that is not listed.

A project is one `.boresh` file in Finder, holding the clips, their framing and
captions, the transcript and the thumbnails. The video itself is not copied: if
Boresh cannot find it, it asks where it is.

## Thumbnail branding

To have every thumbnail show you and follow your brand, put these in
`~/Library/Application Support/Boresh/brand/`:

- `portrait.png`, a photo of you from the chest up. Boresh cuts you out and pastes
  you across the bottom, so your face is never redrawn; Codex draws the rest;
- one or more `.md` brand guides.

Links to files kept elsewhere work too. Without the folder, thumbnails are drawn
from the video frame alone.

## Transcript format

A text file with the start time and the words on the same line:

```
00:00 Welcome back to the channel.
00:04 Today we cut a long video into shorts.
```

A line lasts until the next one starts. SRT and VTT files are not supported yet.

## Privacy

The video file stays on your Mac; a YouTube link is downloaded straight to it. **Find Clips** sends the transcript text to
OpenAI through `codex`. Generating a thumbnail also sends one frame of the clip
and the words spoken in it, plus your brand files if you added them. Both use your
Codex quota.

## Development

```bash
xcodegen -q && xcodebuild -project Boresh.xcodeproj -scheme Boresh -derivedDataPath build test
```

Swift 6, SwiftUI, AVFoundation, Core Image, Core Text and Vision, with no
third-party libraries; YouTube downloads call the `yt-dlp` tool. AVFoundation does not read MKV or WebM. See
[AGENTS.md](AGENTS.md) for the project rules.

## License

[MIT](LICENSE). The files in `_bmad/` belong to the
[BMad Method](https://github.com/bmad-code-org/BMAD-METHOD) and keep its license.
