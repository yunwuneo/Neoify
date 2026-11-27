import Foundation

public struct LyricLine: Sendable, Equatable, Hashable, Identifiable {
    public let id: Int
    public let timeMs: Int
    public let text: String

    public init(id: Int, timeMs: Int, text: String) {
        self.id = id
        self.timeMs = timeMs
        self.text = text
    }
}

public struct TrackLyrics: Sendable, Equatable {
    public let trackName: String
    public let artistName: String
    public let albumName: String?
    public let durationSeconds: Double?
    public let instrumental: Bool
    public let syncedLines: [LyricLine]
    public let plainLyrics: String?

    public var hasSyncedLyrics: Bool {
        !syncedLines.isEmpty
    }

    public var hasPlainLyrics: Bool {
        guard let plainLyrics else { return false }
        return !plainLyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public init(
        trackName: String,
        artistName: String,
        albumName: String? = nil,
        durationSeconds: Double? = nil,
        instrumental: Bool = false,
        syncedLines: [LyricLine] = [],
        plainLyrics: String? = nil
    ) {
        self.trackName = trackName
        self.artistName = artistName
        self.albumName = albumName
        self.durationSeconds = durationSeconds
        self.instrumental = instrumental
        self.syncedLines = syncedLines
        self.plainLyrics = plainLyrics
    }

    /// Returns the index of the lyric line active at `progressMs`, or `nil` if before the first line.
    public func activeLineIndex(at progressMs: Int) -> Int? {
        guard !syncedLines.isEmpty else { return nil }
        var low = 0
        var high = syncedLines.count - 1
        var result: Int?

        while low <= high {
            let mid = (low + high) / 2
            if syncedLines[mid].timeMs <= progressMs {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }
}

public enum LRCParser {
    /// Parses standard LRC text (`[mm:ss.xx]` or `[mm:ss.xxx]`, including multiple tags per line)
    /// into time-sorted `LyricLine` entries.
    public static func parse(_ lrcText: String) -> [LyricLine] {
        var rawEntries: [(timeMs: Int, text: String)] = []
        let lines = lrcText.components(separatedBy: .newlines)

        for rawLine in lines {
            let trimmedLine = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmedLine.isEmpty else { continue }

            var timestamps: [Int] = []
            var cursor = trimmedLine.startIndex

            while cursor < trimmedLine.endIndex, trimmedLine[cursor] == "[" {
                guard let closing = trimmedLine[cursor...].firstIndex(of: "]") else {
                    break
                }
                let tagStart = trimmedLine.index(after: cursor)
                let tag = String(trimmedLine[tagStart..<closing])
                if let parsedMs = parseTimestamp(tag) {
                    timestamps.append(parsedMs)
                }
                cursor = trimmedLine.index(after: closing)
            }

            guard !timestamps.isEmpty else { continue }
            let lyricText = trimmedLine[cursor...].trimmingCharacters(in: .whitespaces)
            guard !lyricText.isEmpty else { continue }

            for ms in timestamps {
                rawEntries.append((timeMs: ms, text: lyricText))
            }
        }

        rawEntries.sort { $0.timeMs < $1.timeMs }
        return rawEntries.enumerated().map { index, entry in
            LyricLine(id: index, timeMs: entry.timeMs, text: entry.text)
        }
    }

    private static func parseTimestamp(_ tag: String) -> Int? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2,
              let minutes = Int(parts[0]),
              minutes >= 0 else {
            return nil
        }

        let secParts = parts[1].split(separator: ".")
        guard let seconds = Int(secParts[0]), seconds >= 0, seconds < 60 else {
            return nil
        }

        let millis: Int
        if secParts.count == 2 {
            let frac = String(secParts[1])
            guard let fracInt = Int(frac), fracInt >= 0 else { return nil }
            switch frac.count {
            case 1: millis = fracInt * 100
            case 2: millis = fracInt * 10
            case 3: millis = fracInt
            default:
                let prefix3 = String(frac.prefix(3))
                millis = Int(prefix3) ?? 0
            }
        } else if secParts.count == 1 {
            millis = 0
        } else {
            return nil
        }

        return (minutes * 60 + seconds) * 1000 + millis
    }
}
