import AVFoundation
import XCTest
import os

@testable import Boresh

final class BoreshTests: XCTestCase {
    func testSeconds() {
        XCTAssertEqual(Transcript.seconds("23:32"), 1412)
        XCTAssertEqual(Transcript.seconds("1:02:15"), 3735)
        XCTAssertEqual(Transcript.seconds("00:00:10,500"), 10.5)
        for bad in ["23", "23:75", "23:3", "-1:00", "23:32abc", "1:75:00", ""] {
            XCTAssertNil(Transcript.seconds(bad), bad)
        }
    }

    func testParseYouTubeStyleTranscript() {
        let raw = "\u{FEFF}23:32\r\n\r\n23:32 تمام ویدیو\r\n23:35\r\n\u{200F}23:35 خودتون رو\r\nادامه\r\n"
        XCTAssertEqual(Transcript.parse(raw, duration: 1500), [
            Cue(start: 1412, end: 1415, text: "تمام ویدیو"),
            Cue(start: 1415, end: 1500, text: "خودتون رو ادامه"),
        ])
        XCTAssertEqual(Transcript.parse("just some notes", duration: 10), [])
    }

    func testDecodeDropsClipsOutsideTheVideo() throws {
        func clip(_ start: String, _ end: String) -> String {
            #"{"start":"\#(start)","end":"\#(end)","title":"t","first_line":"f","reason":"r"}"#
        }
        let json = "{\"clips\":[\(clip("00:10", "01:10")),\(clip("02:00", "01:00")),"
            + "\(clip("09:00", "10:00")),\(clip("soon", "01:00")),\(clip("01:30", "02:40"))]}"
        let clips = try ClipPicker.decode(Data(json.utf8), duration: 150)
        XCTAssertEqual(clips.map { [$0.start, $0.end] }, [[10, 70], [90, 150]])
    }

    func testDecodeOrdersByPriority() throws {
        func clip(_ priority: Int, _ start: String) -> String {
            #"{"priority":\#(priority),"start":"\#(start)","end":"02:00","title":"\#(priority)","reason":"r"}"#
        }
        let json = "{\"clips\":[\(clip(3, "00:10")),\(clip(1, "00:20")),\(clip(2, "00:30"))]}"
        let clips = try ClipPicker.decode(Data(json.utf8), duration: 150)
        XCTAssertEqual(clips.map(\.title), ["1", "2", "3"])
    }

    func testDecodeKeepsTheDescription() throws {
        let json = #"{"clips":[{"start":"00:10","end":"01:10","title":"t","description":"d","reason":"r"}]}"#
        let clips = try ClipPicker.decode(Data(json.utf8), duration: 150)
        XCTAssertEqual(clips.first?.postDescription, "d")
    }

    func testClipsSavedWithoutADescriptionStillLoad() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000000","start":1,"end":2,"title":"t","reason":"r","zoom":0,"pan":0}"#
        XCTAssertNil(try JSONDecoder().decode(Clip.self, from: Data(json.utf8)).postDescription)
    }

    func testThumbnailIsCroppedToShortSize() throws {
        let square = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 500, height: 500))
        let png = try XCTUnwrap(CIContext().pngRepresentation(
            of: square, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB()))
        let finished = try XCTUnwrap(CIImage(data: Thumbnail.finish(png)))
        XCTAssertEqual(finished.extent.size, VerticalExport.size)
        XCTAssertThrowsError(try Thumbnail.finish(Data("not a picture".utf8)))
    }

    func testBrandFilesAreCopiedThroughLinks() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: "boresh-test-\(UUID().uuidString)")
        let brand = root.appending(path: "brand"), work = root.appending(path: "work")
        for folder in [brand, work] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        defer { try? files.removeItem(at: root) }

        XCTAssertEqual(try Thumbnail.copyBrand(from: root.appending(path: "none"), to: work), [])

        let original = root.appending(path: "me.png")
        try Data("photo".utf8).write(to: original)
        try files.createSymbolicLink(at: brand.appending(path: "portrait.png"), withDestinationURL: original)
        XCTAssertThrowsError(try Thumbnail.copyBrand(from: brand, to: work))

        try Data("rules".utf8).write(to: brand.appending(path: "bible.md"))
        XCTAssertEqual(try Thumbnail.copyBrand(from: brand, to: work), ["bible.md", "portrait.png"])
        XCTAssertEqual(try Data(contentsOf: work.appending(path: "portrait.png")), Data("photo".utf8))

        try files.removeItem(at: original)
        XCTAssertThrowsError(try Thumbnail.copyBrand(from: brand, to: work))
    }

    /// Set BORESH_LIVE_CODEX=1 to call the real codex CLI (uses your quota).
    func testThumbnailWithRealCodex() async throws {
        guard ProcessInfo.processInfo.environment["BORESH_LIVE_CODEX"] == "1" else {
            throw XCTSkip("BORESH_LIVE_CODEX is not set")
        }
        let plain = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 1280, height: 720))
        let frame = try XCTUnwrap(CIContext().jpegRepresentation(
            of: plain, colorSpace: CGColorSpaceCreateDeviceRGB()))
        let picture = try await ClipPicker.thumbnail(
            title: "Test your backups", clipText: "A backup you never restored is only a hope.", frame: frame)
        let result = XCTAttachment(data: try Thumbnail.finish(picture), uniformTypeIdentifier: "public.jpeg")
        result.lifetime = .keepAlways
        add(result)
    }

    func testZoomScaleGoesFromFitToCover() {
        let wide: CGFloat = 16.0 / 9
        XCTAssertEqual(VerticalExport.zoomScale(0, videoAspect: wide), 1)
        // 16:9 fitted in 1080 wide is 607.5 tall; covering 1920 needs this much.
        XCTAssertEqual(VerticalExport.zoomScale(1, videoAspect: wide), 1920 / 607.5, accuracy: 0.001)
        XCTAssertEqual(VerticalExport.zoomScale(2, videoAspect: wide), 1920 / 607.5, accuracy: 0.001)
        XCTAssertEqual(VerticalExport.zoomScale(1, videoAspect: 9.0 / 16), 1, accuracy: 0.001)
    }

    func testPanStaysInsideTheEnlargedFrame() {
        let canvas = VerticalExport.size
        func offset(_ pan: Double, _ zoom: Double) -> CGFloat {
            VerticalExport.panOffset(pan, zoom: zoom, videoAspect: 16.0 / 9, canvas: canvas)
        }
        XCTAssertEqual(offset(1, 0), 0)
        // Filled, a 16:9 frame is 3413.3 wide on a 1080 canvas.
        XCTAssertEqual(offset(-1, 1), 1166.7, accuracy: 0.1)
        XCTAssertEqual(offset(1, 1), -1166.7, accuracy: 0.1)
        XCTAssertEqual(offset(5, 1), offset(1, 1))
        XCTAssertEqual(offset(0, 1), 0)
    }

    @MainActor
    func testCaptionsCoverOnlyTheClip() {
        let cues = [Cue(start: 0, end: 5, text: "سلام"), Cue(start: 5, end: 100, text: "دنیا"),
                    Cue(start: 100, end: 105, text: "بعدی")]
        let made = Captions.make(cues, from: 6, to: 90, style: .box, family: Captions.defaultFamily)
        XCTAssertEqual(made.map { [$0.start, $0.end] }, [[5, 12]])
        XCTAssertTrue(Captions.make(cues, from: 0, to: 90, style: .off, family: "Vazirmatn").isEmpty)
    }

    @MainActor
    func testDraggedCaptionMovesAndStaysInTheFrame() throws {
        func area(_ offset: CGSize) throws -> CGRect {
            try XCTUnwrap(Captions.image("Hello", style: .box, family: Captions.defaultFamily, offset: offset)).extent
        }
        let usual = try area(.zero)
        XCTAssertEqual(try area(CGSize(width: 100, height: 500)), usual.offsetBy(dx: 100, dy: 500))
        XCTAssertEqual(try area(CGSize(width: 0, height: 5000)).maxY, VerticalExport.size.height)
        XCTAssertEqual(try area(CGSize(width: 0, height: -5000)).minY, 0)
    }

    @MainActor
    func testEveryStyleDrawsACaption() {
        for style in CaptionStyle.allCases where style != .off {
            for text in ["هوش مصنوعی جای برنامه‌نویس رو می‌گیره؟", "Hello", "!!!"] {
                XCTAssertNotNil(Captions.image(text, style: style, family: Captions.defaultFamily), style.rawValue)
            }
        }
        XCTAssertEqual(Captions.keyword(in: "a longest, word"), NSRange(location: 2, length: 7))
    }

    func testRightToLeftDetection() {
        XCTAssertTrue("هوش مصنوعی AI".isRightToLeft)
        XCTAssertFalse("Artificial intelligence, 2026".isRightToLeft)
    }

    func testFaceTrackSmoothsAndCentres() {
        XCTAssertEqual(FaceTrack.smooth([nil, nil]), [])
        XCTAssertEqual(FaceTrack.smooth([nil, 0.5, 0.51, nil]), [0.5, 0.5, 0.5, 0.5])
        let moved = FaceTrack.smooth([0.2, 0.2, 0.8, 0.8, 0.8, 0.8])
        XCTAssertEqual(moved, moved.sorted())
        XCTAssertGreaterThan(moved.last!, 0.65)
        let track = FaceTrack(start: 10, centres: [0.5, 0.7])
        XCTAssertEqual(track.centre(at: 10.1), 0.6, accuracy: 0.001)
        XCTAssertEqual(track.pan(at: 10, zoom: 1, videoAspect: 16.0 / 9, canvas: VerticalExport.size), 0)
        // A face right of centre pans right; the offset then moves the picture left.
        XCTAssertGreaterThan(track.pan(at: 10.2, zoom: 1, videoAspect: 16.0 / 9, canvas: VerticalExport.size), 0)
        XCTAssertEqual(track.pan(at: 10.2, zoom: 0, videoAspect: 16.0 / 9, canvas: VerticalExport.size), 0)
    }

    /// Set BORESH_FACE_VIDEO to a video of 3 s or more that shows a face.
    func testFindsAFace() async throws {
        guard let path = ProcessInfo.processInfo.environment["BORESH_FACE_VIDEO"] else {
            throw XCTSkip("BORESH_FACE_VIDEO is not set")
        }
        let track = try await FaceTrack.find(in: URL(filePath: path), from: 0, to: 3)
        let found = try XCTUnwrap(track)
        print("face centre", found.centre(at: 1))
        XCTAssertTrue((0.2...0.8).contains(found.centre(at: 1)))

        // Follow it through the whole video and write the result next to the input.
        let seconds = try await AVURLAsset(url: URL(filePath: path)).load(.duration).seconds
        let full = try await FaceTrack.find(in: URL(filePath: path), from: 0, to: seconds)
        let whole = try XCTUnwrap(full)
        print("face centres", whole.centres.map { Int($0 * 100) })
        let output = URL(filePath: path).deletingLastPathComponent().appending(path: "followed.mp4")
        try? FileManager.default.removeItem(at: output)
        try await VerticalExport.export(source: URL(filePath: path), start: 0, end: seconds,
                                        zoom: 1, pan: 0, face: whole, to: output)
    }

    /// Set BORESH_SAMPLE_VIDEO to a video of 5 s or more to run this.
    func testExportIsVerticalAndTrimmed() async throws {
        guard let path = ProcessInfo.processInfo.environment["BORESH_SAMPLE_VIDEO"] else {
            throw XCTSkip("BORESH_SAMPLE_VIDEO is not set")
        }
        let output = URL(filePath: path).deletingLastPathComponent().appending(path: "short.mp4")
        let reported = OSAllocatedUnfairLock(initialState: [Double]())
        try await VerticalExport.export(source: URL(filePath: path), start: 1, end: 4, to: output) { done in
            reported.withLock { $0.append(done) }
        }
        let values = reported.withLock { $0 }
        print("export progress reports", values.count, values.suffix(3))
        XCTAssertFalse(values.isEmpty)
        XCTAssertEqual(values, values.sorted())
        XCTAssertTrue(values.allSatisfy { (0...1).contains($0) })
        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 3, accuracy: 0.2)
        let video = try await asset.loadTracks(withMediaType: .video)
        let size = try await video[0].load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audio.count, 1)
        // One copy per caption style, shown from second 2 of the source, for looking at.
        for style in CaptionStyle.allCases where style != .off {
            let captions = await Captions.make(
                [Cue(start: 2, end: 4, text: "هوش مصنوعی AI جای برنامه‌نویس‌ها رو می‌گیره؟ مسئولیتش با کیه")],
                from: 1, to: 4, style: style, family: Captions.defaultFamily)
            try await VerticalExport.export(
                source: URL(filePath: path), start: 1, end: 4, captions: captions,
                to: output.deletingLastPathComponent().appending(path: "cap-\(style.rawValue).mp4"))
        }
        // A zoomed copy, left beside the other for looking at.
        let filled = output.deletingLastPathComponent().appending(path: "short-fill.mp4")
        try await VerticalExport.export(source: URL(filePath: path), start: 1, end: 4, zoom: 1, pan: -1, to: filled)
    }

    func testOnlyYouTubeLinksAreAccepted() {
        for good in ["https://www.youtube.com/watch?v=abc", " youtu.be/abc ", "https://m.youtube.com/shorts/abc"] {
            XCTAssertNotNil(YouTube.link(good), good)
        }
        for bad in ["", "abc", "https://youtube.com", "https://example.com/watch?v=abc",
                    "https://notyoutube.com/abc", "file:///etc/passwd", "--exec=ls"] {
            XCTAssertNil(YouTube.link(bad), bad)
        }
    }

    func testCaptionTrackStaysInTheSpokenLanguage() throws {
        func pick(_ language: String?, manual: [String], auto: [String]) throws -> String? {
            func tracks(_ keys: [String]) -> [String: [String]] {
                Dictionary(uniqueKeysWithValues: keys.map { ($0, []) })
            }
            var json: [String: Any] = ["id": "i", "title": "t", "subtitles": tracks(manual),
                                       "automatic_captions": tracks(auto)]
            json["language"] = language
            let info = try JSONDecoder().decode(YouTube.Info.self,
                                                from: JSONSerialization.data(withJSONObject: json))
            return YouTube.captionTrack(info).map { "\($0.language) \($0.automatic)" }
        }
        XCTAssertEqual(try pick("fa", manual: ["en", "fa-IR"], auto: ["fa-orig"]), "fa-IR false")
        XCTAssertEqual(try pick("fa", manual: ["en"], auto: ["en", "fa", "fa-orig"]), "fa-orig true")
        XCTAssertEqual(try pick(nil, manual: ["de", "en"], auto: ["de", "en-orig"]), "en false")
        XCTAssertEqual(try pick(nil, manual: ["fa", "live_chat"], auto: []), "fa false")
        XCTAssertEqual(try pick(nil, manual: ["de", "en"], auto: []), "en false")
        XCTAssertEqual(try pick("en", manual: [], auto: ["en", "fr"]), "en true")
        XCTAssertNil(try pick("fa", manual: ["en"], auto: []))
    }

    func testPersianAudioAndCaptionsAreTheDefault() throws {
        func listing(dubs: [String], manual: [String], auto: [String]) throws -> YouTube.Listing {
            func tracks(_ keys: [String]) -> [String: [String]] {
                Dictionary(uniqueKeysWithValues: keys.map { ($0, []) })
            }
            let formats = dubs.enumerated().map { index, code -> [String: Any] in
                ["vcodec": "none", "acodec": "mp4a", "ext": "m4a", "language": code,
                 "language_preference": index == 0 ? 10 : -1]
            }
            let data = try JSONSerialization.data(withJSONObject: [
                "id": "i", "title": "t", "language": dubs.first ?? "en", "formats": formats,
                "subtitles": tracks(manual), "automatic_captions": tracks(auto),
            ])
            return YouTube.Listing(info: try JSONDecoder().decode(YouTube.Info.self, from: data), data: data)
        }
        func defaults(_ listing: YouTube.Listing) -> [String?] {
            let audio = listing.defaultAudio
            return [audio?.code, listing.defaultSubtitle(for: audio)?.code]
        }
        // A Persian dub wins, with Persian text even if only YouTube's translation exists.
        XCTAssertEqual(defaults(try listing(dubs: ["en", "de", "fa"], manual: [], auto: ["en-orig", "fa", "de"])),
                       ["fa", "fa"])
        // Without a dub: the original sound, with the creator's Persian text.
        XCTAssertEqual(defaults(try listing(dubs: ["en", "de"], manual: ["en", "fa"], auto: ["en-orig"])),
                       ["en", "fa"])
        // A translation is offered, but not picked for sound in another language.
        let translated = try listing(dubs: [], manual: [], auto: ["en-orig", "en", "fa", "fr"])
        XCTAssertEqual(defaults(translated), [nil, "en-orig"])
        XCTAssertEqual(translated.subtitles.map(\.name), ["English (automatic)", "Persian (auto-translated)"])
        // Choosing another dub brings its text along.
        let dubbed = try listing(dubs: ["en", "de"], manual: ["en", "de"], auto: [])
        XCTAssertEqual(dubbed.defaultSubtitle(for: dubbed.audios.first { $0.code == "de" })?.code, "de")
        // One language is nothing to choose.
        XCTAssertFalse(try listing(dubs: ["fa"], manual: [], auto: ["fa-orig", "fa"]).hasChoice)
    }

    func testSourceLinkFromDownloadedFileName() {
        func source(_ name: String) -> String? { YouTube.source(of: URL(filePath: "/tmp/\(name)")) }
        XCTAssertEqual(source("A talk [dQw4w9WgXcQ].mp4"), "https://youtu.be/dQw4w9WgXcQ")
        XCTAssertEqual(source("A talk [dQw4w9WgXcQ].fa.mp4"), "https://youtu.be/dQw4w9WgXcQ")
        XCTAssertNil(source("A talk.mp4"))
        XCTAssertNil(source("A talk [draft].mp4"))
        XCTAssertNil(source("A talk [dQw4w9WgXcQ] edited.mp4"))
    }

    func testTranscriptFromYouTubeCaptions() throws {
        let json = #"""
        {"events":[{"tStartMs":0,"dDurationMs":9000,"id":1},
         {"tStartMs":1200,"segs":[{"utf8":"سلام"},{"utf8":" دوستان"}]},
         {"tStartMs":1900,"segs":[{"utf8":"same\nsecond"}]},
         {"tStartMs":2000,"aAppend":1,"segs":[{"utf8":"\n"}]},
         {"tStartMs":3723000,"segs":[{"utf8":"late"}]}]}
        """#
        let text = try YouTube.transcript(json3: Data(json.utf8))
        XCTAssertEqual(text, "00:01 سلام دوستان same second\n1:02:03 late")
        XCTAssertEqual(Transcript.parse(text, duration: 4000).map(\.start), [1, 3723])
    }

    func testDownloadedFileNames() {
        XCTAssertEqual(YouTube.fileName(title: "a/b: c", id: "x1"), "a b  c [x1]")
        XCTAssertEqual(YouTube.fileName(title: "..", id: "x1"), "x1")
        XCTAssertLessThan(YouTube.fileName(title: String(repeating: "س", count: 300), id: "x1").utf8.count, 200)
    }

    /// Set BORESH_LIVE_YOUTUBE to a video link to download it (uses the network).
    func testDownloadsFromYouTube() async throws {
        guard let link = ProcessInfo.processInfo.environment["BORESH_LIVE_YOUTUBE"] else {
            throw XCTSkip("BORESH_LIVE_YOUTUBE is not set")
        }
        let url = try XCTUnwrap(YouTube.link(link))
        let folder = FileManager.default.temporaryDirectory.appending(path: "boresh-live-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let steps = OSAllocatedUnfairLock(initialState: [String]())
        let listing = try await YouTube.read(url)
        func download(to folder: URL, progress: @escaping YouTube.Progress) async throws -> YouTube.Result {
            let audio = listing.defaultAudio
            return try await YouTube.download(listing, audio: audio, subtitle: listing.defaultSubtitle(for: audio),
                                              to: folder, progress: progress)
        }
        let result = try await download(to: folder) { step, _ in
            steps.withLock { $0.append(step) }
        }
        print("steps", Set(steps.withLock { $0 }), result.video.lastPathComponent, result.captionError ?? "")
        let asset = AVURLAsset(url: result.video)
        let video = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual([video.count, audio.count], [1, 1])
        let duration = try await asset.load(.duration).seconds
        let text = try String(contentsOf: XCTUnwrap(result.transcript), encoding: .utf8)
        print("duration", duration, "transcript", text.prefix(200))
        XCTAssertFalse(Transcript.parse(text, duration: duration).isEmpty)
        // "Me at the zoo" is 19 seconds; a doubled length would show here.
        if url.absoluteString.contains("jNQXAC9IVRw") { XCTAssertEqual(duration, 19, accuracy: 1) }
        // The downloaded file has to survive the app's own export.
        try await VerticalExport.export(source: result.video, start: 1, end: 4,
                                        to: folder.appending(path: "short.mp4"))

        // Cancelling stops the tool and leaves no half-written video.
        let other = folder.appending(path: "cancelled")
        let task = Task {
            try await YouTube.download(listing, audio: nil, subtitle: nil, to: other) { _, _ in }
        }
        try await Task.sleep(for: .seconds(1))
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("the download was not cancelled")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: other.path), [])
    }

    /// Set BORESH_LIVE_CODEX=1 to call the real codex CLI (uses your quota).
    func testPickWithRealCodex() async throws {
        guard ProcessInfo.processInfo.environment["BORESH_LIVE_CODEX"] == "1" else {
            throw XCTSkip("BORESH_LIVE_CODEX is not set")
        }
        let lines = [
            "Welcome back to the channel.", "Today one mistake cost me a week of work.",
            "I had no backup of my database.", "I ran a delete without a where clause.",
            "Every customer row vanished.", "The logs saved me in the end.",
            "So now I test restores every Friday.", "A backup you never restored is only a hope.",
        ]
        let transcript = lines.enumerated()
            .map { String(format: "%02d:%02d %@", $0.offset * 10 / 60, $0.offset * 10 % 60, $0.element) }
            .joined(separator: "\n")
        let clips = try await ClipPicker.pick(transcript: transcript, duration: 80)
        XCTAssertFalse(clips.isEmpty)
        XCTAssertFalse(clips.first?.postDescription?.isEmpty ?? true)
        let text = try await ClipPicker.write(clipText: lines.joined(separator: "\n"))
        XCTAssertFalse(text.title.isEmpty)
        XCTAssertFalse(text.description.isEmpty)
    }
}
