import XCTest

@testable import Boresh

final class YouTubeShareTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func post(title: String = "t", description: String = "", after: TimeInterval = 3600) -> YouTubeShare.Post {
        YouTubeShare.Post(title: title, description: description, publishAt: now.addingTimeInterval(after))
    }

    func testOnlyPublicVideosCountAsPublished() throws {
        let answer = Data(#"{"items":[{"id":"a","status":{"privacyStatus":"public"}},{"id":"b","status":{"privacyStatus":"private"}}]}"#.utf8)
        XCTAssertEqual(try YouTubeShare.publicVideos(in: answer), ["a"])
    }

    func testDefaultsToTomorrowAtTheChosenTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        let evening = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23)))
        let publish = YouTubeShare.defaultPublish(minutes: 11 * 60 + 30, now: evening, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day, .hour, .minute], from: publish),
                       DateComponents(year: 2027, month: 1, day: 1, hour: 11, minute: 30))
    }

    func testRefusesWhatYouTubeWouldNotTake() {
        XCTAssertNil(YouTubeShare.problem(with: post(), now: now))
        XCTAssertNotNil(YouTubeShare.problem(with: post(title: " <> "), now: now))
        XCTAssertNotNil(YouTubeShare.problem(with: post(title: String(repeating: "a", count: 101)), now: now))
        XCTAssertNotNil(YouTubeShare.problem(with: post(description: String(repeating: "س", count: 2501)), now: now))
        // A time that has passed would publish at once.
        XCTAssertNotNil(YouTubeShare.problem(with: post(after: 60), now: now))
    }

    func testMetadataSchedulesAPrivateVideo() throws {
        let data = try YouTubeShare.metadata(post(title: " <سلام> ", after: 0))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: [String: Any]])
        XCTAssertEqual(json["snippet"]?["title"] as? String, "سلام")
        XCTAssertEqual(json["status"]?["privacyStatus"] as? String, "private")
        XCTAssertEqual(json["status"]?["publishAt"] as? String, "2027-01-15T08:00:00Z")
        XCTAssertEqual(json["status"]?["selfDeclaredMadeForKids"] as? Bool, false)
    }

    func testReadsOnlyADesktopClientFile() throws {
        let client = try YouTubeShare.Client(json: Data(#"{"installed":{"client_id":"i","client_secret":"s"}}"#.utf8))
        XCTAssertEqual(client.id, "i")
        XCTAssertThrowsError(try YouTubeShare.Client(json: Data(#"{"web":{"client_id":"i","client_secret":"s"}}"#.utf8)))
    }

    func testChallengeMatchesTheStandardExample() {
        // RFC 7636, appendix B.
        XCTAssertEqual(YouTubeShare.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
                       "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testFormEncodesEverythingSpecial() {
        XCTAssertEqual(String(decoding: YouTubeShare.form(["b": "1+2&3", "a": "x/y"]), as: UTF8.self),
                       "a=x%2Fy&b=1%2B2%263")
    }

    func testSignInPortAnswersOnlyItsOwnSignIn() async throws {
        let server = try LoopbackServer(state: "mine")
        defer { server.stop() }
        let port = try await server.start()
        func visit(_ query: String) async throws -> Int {
            let url = try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/?\(query)"))
            let (_, response) = try await URLSession.shared.data(from: url)
            return try XCTUnwrap(response as? HTTPURLResponse).statusCode
        }
        let stranger = try await visit("code=bad&state=other")
        XCTAssertEqual(stranger, 404)
        let google = try await visit("code=4%2Fabc&state=mine")
        XCTAssertEqual(google, 200)
        let code = try await server.code(timeout: .seconds(5))
        XCTAssertEqual(code, "4/abc")
    }

    func testUploadsInTwoStepsAndReturnsTheVideo() async throws {
        let file = URL.temporaryDirectory.appending(path: "boresh-test-\(UUID().uuidString).mp4")
        try Data("video".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeYouTube.self]
        let id = try await YouTubeShare.upload(file, post: post(), access: "token",
                                               session: URLSession(configuration: configuration)) { _ in }
        XCTAssertEqual(id, "abc123")
    }

    func testWaitsForProcessing() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeYouTube.self]
        let session = URLSession(configuration: configuration)
        let done = try await YouTubeShare.waitUntilProcessed("abc123", access: "token", session: session,
                                                             every: .zero, tries: 2)
        XCTAssertTrue(done)
        let refused = try await YouTubeShare.waitUntilProcessed("abc123", access: "stale", session: session,
                                                                every: .zero, tries: 2)
        XCTAssertFalse(refused)
    }

    func testSetsTheThumbnail() async throws {
        let file = URL.temporaryDirectory.appending(path: "boresh-test-\(UUID().uuidString).jpg")
        try Data("picture".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeYouTube.self]
        let session = URLSession(configuration: configuration)
        try await YouTubeShare.setThumbnail(file, video: "abc123", access: "token", session: session)
        do {
            try await YouTubeShare.setThumbnail(file, video: "abc123", access: "stale", session: session)
            XCTFail("A refusal must be reported.")
        } catch {}
    }
}

/// Answers the two requests of a resumable upload, without a network.
private final class FakeYouTube: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let starting = request.httpMethod == "POST"
        let authorized = request.value(forHTTPHeaderField: "Authorization") == "Bearer token"
        let headers = starting ? ["Location": "https://upload.example/session"] : [:]
        let response = HTTPURLResponse(url: request.url!, statusCode: authorized ? 200 : 401,
                                       httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((starting ? "" : request.url?.query?.contains("processingDetails") == true
            ? #"{"items":[{"processingDetails":{"processingStatus":"succeeded"}}]}"# : #"{"id":"abc123"}"#).utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
