import CryptoKit
import Foundation
import Network
import Security

/// Uploads a short to the user's channel with the YouTube Data API, private until
/// the time it is scheduled for. Downloading from YouTube is `YouTube`'s job.
enum YouTubeShare {
    /// The "Desktop app" OAuth client of the user's own Google Cloud project, as
    /// downloaded from Google. Outside the app and the repository.
    struct Client: Equatable, Sendable {
        let id, secret: String

        static let file = URL.applicationSupportDirectory.appending(path: "Boresh/youtube-client.json")

        init(json: Data) throws {
            struct File: Decodable {
                struct Installed: Decodable { let client_id, client_secret: String }
                let installed: Installed
            }
            guard let found = try? JSONDecoder().decode(File.self, from: json).installed else {
                throw BoreshError("That is not the client file of a \"Desktop app\" OAuth client.")
            }
            id = found.client_id
            secret = found.client_secret
        }

        static func load() -> Client? {
            (try? Data(contentsOf: file)).flatMap { try? Client(json: $0) }
        }

        /// Keeps a copy of the chosen file where `load` looks.
        static func install(_ source: URL) throws -> Client {
            let data = try Data(contentsOf: source)
            let client = try Client(json: data)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return client
        }
    }

    struct Channel: Codable, Equatable, Sendable {
        let name: String
        let picture: URL?
    }

    /// What is posted with the video.
    struct Post: Equatable, Sendable {
        var title, description: String
        var publishAt: Date
        var madeForKids = false
    }

    static let titleLimit = 100
    /// YouTube counts the description in bytes, so Persian fits about half as much.
    static let descriptionLimit = 5000
    /// A time that has passed publishes at once, so leave room for the export and upload.
    static let leadTime: TimeInterval = 15 * 60

    /// YouTube refuses angle brackets in titles and descriptions.
    static func clean(_ text: String) -> String {
        text.replacing("<", with: "").replacing(">", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Why this cannot be posted yet, nil when it can.
    static func problem(with post: Post, now: Date = .now) -> String? {
        let title = clean(post.title)
        if title.isEmpty { return "Add a title." }
        if title.unicodeScalars.count > titleLimit { return "The title is too long." }
        if clean(post.description).utf8.count > descriptionLimit { return "The description is too long." }
        if post.publishAt < now.addingTimeInterval(leadTime) { return "Choose a time at least 15 minutes from now." }
        return nil
    }

    /// Tomorrow at this many minutes after midnight.
    static func defaultPublish(minutes: Int, now: Date = .now, calendar: Calendar = .current) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86_400)
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: tomorrow) ?? tomorrow
    }

    static func studio(_ video: String) -> URL {
        URL(string: "https://studio.youtube.com/video")!.appending(path: video).appending(path: "edit")
    }

    // MARK: Signing in

    private static let scopes = ["https://www.googleapis.com/auth/youtube.upload",
                                 "https://www.googleapis.com/auth/youtube.readonly"]

    /// Signs in through the default browser, which is sent back to a port only
    /// this Mac can reach. Returns the token that later uploads start from.
    static func signIn(_ client: Client, open: @MainActor (URL) -> Void) async throws
        -> (refresh: String, channel: Channel) {
        let verifier = random()
        let state = random()
        let server = try LoopbackServer(state: state)
        defer { server.stop() }
        let redirect = "http://127.0.0.1:\(try await server.start())"
        var page = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        page.queryItems = [
            "client_id": client.id, "redirect_uri": redirect, "response_type": "code",
            "scope": scopes.joined(separator: " "), "state": state,
            "code_challenge": challenge(verifier), "code_challenge_method": "S256",
            "access_type": "offline", "prompt": "consent",
        ].map { URLQueryItem(name: $0.key, value: $0.value) }
        await open(page.url!)

        let code = try await server.code(timeout: .seconds(300))
        let tokens = try await token(client, ["grant_type": "authorization_code", "code": code,
                                              "code_verifier": verifier, "redirect_uri": redirect])
        // Google lets each permission be unticked.
        let granted = Set(tokens.scope?.split(separator: " ").map(String.init) ?? [])
        guard let refresh = tokens.refresh_token, granted.isSuperset(of: scopes) else {
            throw BoreshError("Allow both YouTube permissions to connect.")
        }
        return (refresh, try await channel(tokens.access_token))
    }

    private struct Tokens: Decodable {
        let access_token: String
        let refresh_token, scope: String?
    }

    /// A short-lived token for one upload.
    static func accessToken(_ client: Client, refresh: String, session: URLSession = .shared) async throws -> String {
        try await token(client, ["grant_type": "refresh_token", "refresh_token": refresh],
                        session: session).access_token
    }

    /// The sign-in no longer works; the user has to connect again.
    struct Expired: LocalizedError {
        let errorDescription: String? = "Your YouTube sign-in has expired. Connect again."
    }

    private static func token(_ client: Client, _ fields: [String: String],
                              session: URLSession = .shared) async throws -> Tokens {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form(fields.merging(["client_id": client.id, "client_secret": client.secret]) { $1 })
        let (data, response) = try await session.data(for: request)
        if String(decoding: data, as: UTF8.self).contains("\"invalid_grant\"") { throw Expired() }
        try check(response, data)
        return try JSONDecoder().decode(Tokens.self, from: data)
    }

    /// Takes Boresh's access away at Google. Best effort; the token is forgotten either way.
    static func revoke(_ refresh: String) async {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form(["token": refresh])
        _ = try? await URLSession.shared.data(for: request)
    }

    static func form(_ fields: [String: String]) -> Data {
        let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        func encode(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }
        return Data(fields.sorted { $0.key < $1.key }
            .map { "\(encode($0.key))=\(encode($0.value))" }.joined(separator: "&").utf8)
    }

    private static func random() -> String {
        base64URL(Data(SymmetricKey(size: .bits256).withUnsafeBytes { Array($0) }))
    }

    static func challenge(_ verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }

    // MARK: API

    private static func channel(_ access: String) async throws -> Channel {
        struct Answer: Decodable {
            struct Item: Decodable {
                struct Snippet: Decodable {
                    struct Picture: Decodable { let url: URL }
                    let title: String
                    let thumbnails: [String: Picture]?
                }
                let snippet: Snippet
            }
            let items: [Item]?
        }
        var request = URLRequest(url: URL(string:
            "https://www.googleapis.com/youtube/v3/channels?part=snippet&mine=true")!)
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response, data)
        guard let found = try JSONDecoder().decode(Answer.self, from: data).items?.first?.snippet else {
            throw BoreshError("This Google account has no YouTube channel.")
        }
        return Channel(name: found.title, picture: found.thumbnails?["default"]?.url)
    }

    /// Which of these videos YouTube shows to everyone. Takes at most 50.
    static func publicVideos(_ ids: [String], access: String,
                             session: URLSession = .shared) async throws -> Set<String> {
        var address = URLComponents(string: "https://www.googleapis.com/youtube/v3/videos")!
        address.queryItems = [URLQueryItem(name: "part", value: "status"),
                              URLQueryItem(name: "id", value: ids.joined(separator: ","))]
        var request = URLRequest(url: address.url!)
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        try check(response, data)
        return try publicVideos(in: data)
    }

    static func publicVideos(in data: Data) throws -> Set<String> {
        struct Answer: Decodable {
            struct Item: Decodable {
                struct Status: Decodable { let privacyStatus: String }
                let id: String
                let status: Status
            }
            let items: [Item]
        }
        return Set(try JSONDecoder().decode(Answer.self, from: data).items
            .filter { $0.status.privacyStatus == "public" }.map(\.id))
    }

    static func metadata(_ post: Post) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "snippet": ["title": clean(post.title), "description": clean(post.description), "categoryId": "22"],
            "status": ["privacyStatus": "private", "publishAt": post.publishAt.formatted(.iso8601),
                       "selfDeclaredMadeForKids": post.madeForKids],
        ], options: .sortedKeys)
    }

    /// Uploads the file and returns the new video's id.
    static func upload(_ file: URL, post: Post, access: String, session: URLSession = .shared,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> String {
        var start = URLRequest(url: URL(string:
            "https://www.googleapis.com/upload/youtube/v3/videos?uploadType=resumable&part=snippet,status")!)
        start.httpMethod = "POST"
        start.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        start.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        start.setValue("video/mp4", forHTTPHeaderField: "X-Upload-Content-Type")
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        start.setValue(String(size), forHTTPHeaderField: "X-Upload-Content-Length")
        start.httpBody = try metadata(post)
        let (data, response) = try await session.data(for: start)
        try check(response, data)
        guard let location = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location"),
              let target = URL(string: location), target.scheme == "https" else {
            throw BoreshError("YouTube did not accept the upload.")
        }

        var send = URLRequest(url: target)
        send.httpMethod = "PUT"
        send.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        send.setValue("video/mp4", forHTTPHeaderField: "Content-Type")
        struct Video: Decodable { let id: String }
        do {
            let (answer, sent) = try await session.upload(for: send, fromFile: file,
                                                          delegate: UploadProgress(report: progress))
            try check(sent, answer)
            return try JSONDecoder().decode(Video.self, from: answer).id
        } catch {
            // The bytes may have arrived even though the answer did not.
            throw BoreshError("\(error.localizedDescription) Check YouTube Studio before trying again.")
        }
    }

    /// Waits until YouTube has processed an upload: a Short can drop a thumbnail
    /// set before that. False when it is still not done after all the tries.
    static func waitUntilProcessed(_ video: String, access: String, session: URLSession = .shared,
                                   every pause: Duration = .seconds(10), tries: Int = 90) async throws -> Bool {
        struct Answer: Decodable {
            struct Item: Decodable {
                struct Details: Decodable { let processingStatus: String }
                let processingDetails: Details?
            }
            let items: [Item]
        }
        var address = URLComponents(string: "https://www.googleapis.com/youtube/v3/videos")!
        address.queryItems = [URLQueryItem(name: "part", value: "processingDetails"),
                              URLQueryItem(name: "id", value: video)]
        var request = URLRequest(url: address.url!)
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        for _ in 0..<tries {
            // A failed question is asked again, not reported: the video is up.
            if let (data, response) = try? await session.data(for: request),
               (try? check(response, data)) != nil,
               let answer = try? JSONDecoder().decode(Answer.self, from: data),
               answer.items.first?.processingDetails?.processingStatus == "succeeded" { return true }
            try await Task.sleep(for: pause)
        }
        return false
    }

    /// Puts a JPEG on an uploaded video. YouTube allows this only on channels
    /// that have verified a phone number.
    static func setThumbnail(_ picture: URL, video: String, access: String,
                             session: URLSession = .shared) async throws {
        var address = URLComponents(string: "https://www.googleapis.com/upload/youtube/v3/thumbnails/set")!
        address.queryItems = [URLQueryItem(name: "videoId", value: video),
                              URLQueryItem(name: "uploadType", value: "media")]
        var request = URLRequest(url: address.url!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.upload(for: request, fromFile: picture)
        try check(response, data)
    }

    private static func check(_ response: URLResponse, _ data: Data) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard !(200..<300).contains(status) else { return }
        struct Failure: Decodable {
            struct Detail: Decodable { let message: String }
            let error: Detail
        }
        let message = (try? JSONDecoder().decode(Failure.self, from: data))?.error.message
        throw BoreshError("YouTube answered \(status). \(message ?? "")")
    }

    private final class UploadProgress: NSObject, URLSessionTaskDelegate {
        let report: @Sendable (Double) -> Void
        init(report: @escaping @Sendable (Double) -> Void) { self.report = report }

        func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
                        totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
            guard totalBytesExpectedToSend > 0 else { return }
            report(Double(totalBytesSent) / Double(totalBytesExpectedToSend))
        }
    }

    // MARK: Keeping the sign-in

    /// The refresh token, in the login keychain.
    enum Keychain {
        private static var item: [CFString: Any] {
            [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.kalagar.boresh.youtube",
             kSecAttrAccount: "refresh-token"]
        }

        static func read() -> String? {
            var found: CFTypeRef?
            let query = item.merging([kSecReturnData: true]) { $1 }
            guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess,
                  let data = found as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }

        static func write(_ token: String) throws {
            delete()
            let new = item.merging([kSecValueData: Data(token.utf8)]) { $1 }
            guard SecItemAdd(new as CFDictionary, nil) == errSecSuccess else {
                throw BoreshError("The sign-in could not be saved in your keychain.")
            }
        }

        static func delete() { SecItemDelete(item as CFDictionary) }
    }
}

/// Waits on this Mac for the browser to come back from Google with a code.
final class LoopbackServer: Sendable {
    private let listener: NWListener
    private let state: String
    private let queue = DispatchQueue(label: "com.kalagar.boresh.sign-in")
    private let answers: AsyncStream<Result<String, BoreshError>>
    private let answer: AsyncStream<Result<String, BoreshError>>.Continuation

    init(state: String) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        self.state = state
        (answers, answer) = AsyncStream.makeStream()
    }

    /// Returns the port listened on.
    func start() async throws -> UInt16 {
        let (ready, report) = AsyncStream<UInt16?>.makeStream()
        listener.stateUpdateHandler = { [weak listener] change in
            switch change {
            case .ready: report.yield(listener?.port?.rawValue)
            case .failed, .cancelled: report.yield(nil)
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: queue)
            receive(connection, so: Data())
        }
        listener.start(queue: queue)
        for await port in ready {
            if let port { return port }
            break
        }
        try Task.checkCancellation()
        throw BoreshError("Could not wait for the browser to sign in.")
    }

    func stop() { listener.cancel() }

    func code(timeout: Duration) async throws -> String {
        let timer = Task { [answer] in
            try await Task.sleep(for: timeout)
            answer.finish()
        }
        defer { timer.cancel() }
        for await result in answers { return try result.get() }
        try Task.checkCancellation()
        throw BoreshError("The sign-in took too long. Try again.")
    }

    private func receive(_ connection: NWConnection, so far: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, done, error in
            guard let self else { return }
            let request = far + (data ?? Data())
            if let end = request.firstRange(of: Data("\r\n".utf8)) {
                reply(connection, to: String(decoding: request[..<end.lowerBound], as: UTF8.self))
            } else if done || error != nil || request.count > 65_536 {
                connection.cancel()
            } else {
                receive(connection, so: request)
            }
        }
    }

    private func reply(_ connection: NWConnection, to line: String) {
        let result = Self.parse(line, state: state)
        let (status, text) = switch result {
        case .success: ("200 OK", "Boresh is connected. You can close this tab.")
        case .failure: ("200 OK", "Boresh was not connected. You can close this tab.")
        case nil: ("404 Not Found", "Nothing here.")
        }
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\n"
            + "Content-Length: \(text.utf8.count)\r\nConnection: close\r\n\r\n\(text)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { [answer] _ in
            connection.cancel()
            if let result { answer.yield(result) }
        })
    }

    /// The outcome in a request line, nil for requests that are not Google's answer
    /// to this sign-in.
    static func parse(_ line: String, state: String) -> Result<String, BoreshError>? {
        let parts = line.split(separator: " ")
        guard parts.count == 3, parts[0] == "GET",
              let items = URLComponents(string: String(parts[1]))?.queryItems else { return nil }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { return nil }
        if let code = value("code") { return .success(code) }
        return .failure(BoreshError("Google did not connect Boresh: \(value("error") ?? "no code")."))
    }
}
