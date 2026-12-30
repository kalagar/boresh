import Foundation

struct Clip: Identifiable, Equatable, Codable {
    var id = UUID()
    var start: Double
    var end: Double
    var title: String
    var reason: String
    /// Text to post with the short. Optional, so work saved without it still loads.
    var postDescription: String?
    /// 0 shows the whole frame; 1 zooms until it covers the 9:16 canvas.
    var zoom = 0.0
    /// Which part a zoomed frame shows: -1 its left edge, 0 centre, 1 its right edge.
    var pan = 0.0
    /// When set, the frame follows the face and `pan` is ignored.
    var face: FaceTrack?
}

struct BoreshError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum ClipPicker {
    private struct Answer: Decodable {
        struct Item: Decodable {
            let start, end, title, reason: String
            let description: String?
            let priority: Int?
        }
        let clips: [Item]
    }

    /// Codex output is untrusted: drop clips that do not fit inside the video.
    static func decode(_ data: Data, duration: Double) throws -> [Clip] {
        // Highest priority first; without one, Codex's own order stands.
        try JSONDecoder().decode(Answer.self, from: data).clips
            .enumerated()
            .sorted { ($0.element.priority ?? $0.offset + 1, $0.offset) < ($1.element.priority ?? $1.offset + 1, $1.offset) }
            .compactMap { _, item in
            guard let start = Transcript.seconds(item.start),
                  let end = Transcript.seconds(item.end),
                  start < end, start < duration else { return nil }
            return Clip(start: start, end: min(end, duration), title: item.title, reason: item.reason,
                        postDescription: item.description)
        }
    }

    struct PostText: Decodable {
        let title, description: String
    }

    static func pick(transcript: String, duration: Double) async throws -> [Clip] {
        try decode(await ask("prompt", schema: "schema", about: transcript), duration: duration)
    }

    /// A new title and description for one clip, from the words spoken in it.
    static func write(clipText: String) async throws -> PostText {
        try JSONDecoder().decode(PostText.self,
                                 from: await ask("post-prompt", schema: "post-schema", about: clipText))
    }

    /// Sends a prompt and subtitles to the local `codex` CLI and returns its JSON.
    private static func ask(_ name: String, schema schemaName: String, about text: String) async throws -> Data {
        guard let prompt = Bundle.main.url(forResource: name, withExtension: "md"),
              let schema = Bundle.main.url(forResource: schemaName, withExtension: "json")
        else { throw BoreshError("The prompt files are missing from the app.") }

        let dir = FileManager.default.temporaryDirectory
            .appending(path: "boresh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let input = dir.appending(path: "input.txt")
        let output = dir.appending(path: "answer.json")
        let log = dir.appending(path: "codex.log")
        try (String(contentsOf: prompt, encoding: .utf8) + text)
            .write(to: input, atomically: true, encoding: .utf8)
        _ = FileManager.default.createFile(atPath: log.path, contents: nil)

        let process = Process()
        // A login shell, because apps opened from Finder do not inherit your PATH.
        process.executableURL = URL(filePath: "/bin/zsh")
        process.arguments = [
            "-lc",
            #"exec codex exec --skip-git-repo-check --ephemeral -s read-only --output-schema "$1" -o "$2" -"#,
            "zsh", schema.path, output.path,
        ]
        process.currentDirectoryURL = dir
        // Files instead of pipes, so a long log cannot fill a buffer and stall.
        process.standardInput = try FileHandle(forReadingFrom: input)
        let logHandle = try FileHandle(forWritingTo: log)
        process.standardOutput = logHandle
        process.standardError = logHandle

        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
        guard status == 0, let data = try? Data(contentsOf: output) else {
            let tail = (try? String(contentsOf: log, encoding: .utf8))?.suffix(600) ?? ""
            throw BoreshError("codex failed (exit \(status)).\n\(tail)")
        }
        return data
    }
}
