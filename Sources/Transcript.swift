import Foundation

struct Cue: Equatable {
    var start: Double
    var end: Double
    var text: String
}

enum Transcript {
    /// Seconds for `mm:ss` or `h:mm:ss`, with an optional `,ms` / `.ms`.
    static func seconds(_ stamp: String) -> Double? {
        guard let m = stamp.wholeMatch(of: /(?:(\d{1,2}):)?(\d{1,3}):([0-5]\d)([.,]\d{1,3})?/),
              let minutes = Double(m.2), let secs = Double(m.3) else { return nil }
        if m.1 != nil && minutes > 59 { return nil }
        let hours = m.1.flatMap { Double($0) } ?? 0
        let fraction = m.4.flatMap { Double("0." + $0.dropFirst()) } ?? 0
        return hours * 3600 + minutes * 60 + secs + fraction
    }

    /// Reads lines of `23:32 text`. A cue ends where the next one starts.
    /// Lines without a timestamp continue the cue before them.
    static func parse(_ raw: String, duration: Double) -> [Cue] {
        var cues: [Cue] = []
        // Byte order mark and direction marks that editors add to Persian text.
        let invisible = CharacterSet(charactersIn: "\u{FEFF}\u{200E}\u{200F}\u{202B}\u{202C}")
            .union(.whitespaces)
        for line in raw.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: invisible)
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard let first = parts.first else { continue }
            if let start = seconds(String(first)) {
                // A bare timestamp carries no text of its own.
                if parts.count == 2 {
                    cues.append(Cue(start: start, end: start, text: String(parts[1])))
                }
            } else if !cues.isEmpty {
                cues[cues.count - 1].text += " " + line
            }
        }
        for i in cues.indices {
            let next = i + 1 < cues.count ? cues[i + 1].start : duration
            cues[i].end = max(cues[i].start, next)
        }
        return cues
    }
}
