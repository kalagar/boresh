import XCTest

@testable import Boresh

final class ProjectTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "boresh-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func file(_ name: String, _ text: String = "") throws -> URL {
        let url = root.appending(path: name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func project() throws -> Project {
        let video = try file("talk.mp4")
        var project = Project(folder: Project.freeFolder(for: video, in: root), video: video,
                              transcript: try file("talk.txt", "00:00 سلام"),
                              clips: [Clip(start: 1, end: 9, title: "t", reason: "r", zoom: 0.5)],
                              captionStyle: .neon, captionFamily: "Helvetica")
        try project.write()
        return project
    }

    func testReadsBackWhatWasWritten() throws {
        let written = try project()
        let read = try Project.read(written.folder)
        XCTAssertEqual(read.name, "talk")
        XCTAssertEqual(read.clips, written.clips)
        XCTAssertEqual(read.captionStyle, .neon)
        XCTAssertEqual(read.captionFamily, "Helvetica")
        // The transcript is a copy inside the project.
        try FileManager.default.removeItem(at: root.appending(path: "talk.txt"))
        let transcript = try XCTUnwrap(read.transcript)
        XCTAssertEqual(try String(contentsOf: transcript, encoding: .utf8), "00:00 سلام")
    }

    func testFindsARenamedVideo() throws {
        let written = try project()
        try FileManager.default.moveItem(at: written.video, to: root.appending(path: "renamed.mp4"))
        XCTAssertEqual(try Project.read(written.folder).video.lastPathComponent, "renamed.mp4")
    }

    func testSecondProjectOfTheSameNameGetsItsOwnFolder() throws {
        let first = try project()
        XCTAssertEqual(Project.freeFolder(for: first.video, in: root).lastPathComponent, "talk 2.boresh")
    }

    func testProjectNameLeavesOutTheYouTubeID() {
        let video = root.appending(path: "A talk [U1UngPhqdrk].mp4")
        XCTAssertEqual(Project.freeFolder(for: video, in: root).lastPathComponent, "A talk.boresh")
    }

    func testMoveTakesEverythingAlong() throws {
        var moved = try project()
        let old = moved.folder
        try moved.move(to: root.appending(path: "elsewhere.boresh"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        let read = try Project.read(moved.folder)
        XCTAssertEqual(read.clips.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(read.transcript).path))
    }

    func testMoveDoesNotReplaceAnOrdinaryFolder() throws {
        var moved = try project()
        let other = root.appending(path: "other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        XCTAssertThrowsError(try moved.move(to: other))
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
    }

    func testNamesAndClipsFromAProjectAreNotTrusted() throws {
        let folder = root.appending(path: "bad.boresh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let json = #"""
            {"videoPath":"/nowhere.mp4","transcript":"../../secret.txt","clips":[
            {"id":"\#(UUID().uuidString)","start":9,"end":1,"title":"","reason":"","zoom":0,"pan":0},
            {"id":"\#(UUID().uuidString)","start":1,"end":9,"title":"","reason":"","zoom":0,"pan":0,
             "thumbnail":"../../x.jpg"}]}
            """#
        try json.write(to: folder.appending(path: "project.json"), atomically: true, encoding: .utf8)
        let read = try Project.read(folder)
        XCTAssertEqual(read.transcript?.path, folder.appending(path: "secret.txt").path)
        XCTAssertEqual(read.clips.map(\.thumbnail), ["x.jpg"])
    }

    func testRecentProjectsAreNewestFirstWithoutRepeats() throws {
        let suite = "boresh-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = try file("a.boresh"), b = try file("b.boresh")
        for url in [a, b, a] { RecentProjects.add(url, defaults) }
        XCTAssertEqual(RecentProjects.list(defaults).map(\.lastPathComponent), ["a.boresh", "b.boresh"])
        XCTAssertNotNil(RecentProjects.opened(a, defaults))
        RecentProjects.remove(a, defaults)
        XCTAssertEqual(RecentProjects.list(defaults).map(\.lastPathComponent), ["b.boresh"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path))
    }
}
