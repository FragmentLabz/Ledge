import Foundation
import Observation

/// One line of synced lyrics: when it starts (seconds) and the words.
struct LyricLine: Equatable {
    let time: Double
    let text: String
}

enum LyricsState: Equatable {
    case idle, loading, synced, plain, notFound
}

/// Finds lyrics for the current song on LRCLIB (lrclib.net), a free, open, community
/// lyrics database. Many songs have *synced* lyrics there: each line comes with a
/// timestamp, in the ".lrc" format:
///
///     [00:12.30] first line
///     [00:15.85] second line
///
/// Spotify doesn't let other apps read its own lyrics, which is why we look them up.
/// Lyrics are only fetched when you open the lyrics view, never in the background.
@Observable
final class LyricsService {
    private(set) var state: LyricsState = .idle
    private(set) var lines: [LyricLine] = []
    private(set) var plainText = ""

    @ObservationIgnored private var currentKey = ""
    @ObservationIgnored private var task: URLSessionDataTask?

    /// Look up lyrics for a song (does nothing if it's the same song as last time).
    func load(title: String, artist: String, duration: Double) {
        let key = "\(title)|\(artist)"
        guard !title.isEmpty, key != currentKey else { return }
        currentKey = key
        task?.cancel()
        state = .loading
        lines = []
        plainText = ""

        // First try an exact match (title + artist + length), then a looser search
        // with things like "(feat. ...)" removed from the title.
        let exact = Self.url("get", [
            "track_name": title,
            "artist_name": artist,
            "duration": String(Int(duration.rounded())),
        ])
        fetch(exact) { [weak self] result in
            guard let self, self.currentKey == key else { return }
            if let result, self.use(result) { return }
            let search = Self.url("search", [
                "track_name": Self.simplify(title),
                "artist_name": artist,
            ])
            self.fetchList(search) { [weak self] results in
                guard let self, self.currentKey == key else { return }
                let best = results.first(where: { $0.syncedLyrics != nil }) ?? results.first(where: { $0.plainLyrics != nil })
                if let best, self.use(best) { return }
                self.state = .notFound
            }
        }
    }

    /// The line playing at `position` seconds (nil before the first line).
    func lineIndex(at position: Double) -> Int? {
        // Binary search: lines are sorted by time, so we can halve the range each step.
        var low = 0
        var high = lines.count - 1
        var answer: Int?
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= position {
                answer = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return answer
    }

    /// How far through line `index` we are at `position`: 0 = just started, 1 = finished.
    /// A line "lasts" until the next line starts.
    func progress(of index: Int?, at position: Double) -> Double {
        guard let index, lines.indices.contains(index) else { return 0 }
        let start = lines[index].time
        let end = index + 1 < lines.count ? lines[index + 1].time : start + 5
        guard end > start else { return 1 }
        return min(max((position - start) / (end - start), 0), 1)
    }

    // MARK: - Networking

    private struct LRCLibResult: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
    }

    private static func url(_ endpoint: String, _ query: [String: String]) -> URL? {
        var parts = URLComponents(string: "https://lrclib.net/api/\(endpoint)")
        parts?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return parts?.url
    }

    private func request(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 8)
        // LRCLIB asks apps to say who they are.
        request.setValue("Ledge (https://github.com/FragmentLabz/Ledge)", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func fetch(_ url: URL?, done: @escaping (LRCLibResult?) -> Void) {
        guard let url else { done(nil); return }
        task = URLSession.shared.dataTask(with: request(url)) { data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let result = ok ? data.flatMap { try? JSONDecoder().decode(LRCLibResult.self, from: $0) } : nil
            DispatchQueue.main.async { done(result) }
        }
        task?.resume()
    }

    private func fetchList(_ url: URL?, done: @escaping ([LRCLibResult]) -> Void) {
        guard let url else { done([]); return }
        task = URLSession.shared.dataTask(with: request(url)) { data, _, _ in
            let results = data.flatMap { try? JSONDecoder().decode([LRCLibResult].self, from: $0) } ?? []
            DispatchQueue.main.async { done(results) }
        }
        task?.resume()
    }

    /// Use a result if it has lyrics. Synced lyrics win over plain text.
    private func use(_ result: LRCLibResult) -> Bool {
        if let synced = result.syncedLyrics {
            let parsed = Self.parseLRC(synced)
            if !parsed.isEmpty {
                lines = parsed
                state = .synced
                return true
            }
        }
        if let plain = result.plainLyrics, !plain.isEmpty {
            plainText = plain
            state = .plain
            return true
        }
        return false
    }

    // MARK: - Parsing

    /// Turns "[01:02.50] words" lines into LyricLines, sorted by time.
    /// (A line can have several timestamps if it repeats, like "[00:10.00][01:10.00] chorus".)
    static func parseLRC(_ text: String) -> [LyricLine] {
        var result: [LyricLine] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            var rest = Substring(rawLine)
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let stamp = rest[rest.index(after: rest.startIndex)..<close]
                rest = rest[rest.index(after: close)...]
                let pieces = stamp.split(separator: ":")
                if pieces.count == 2, let minutes = Double(pieces[0]), let seconds = Double(pieces[1]) {
                    times.append(minutes * 60 + seconds)
                }
            }
            let words = rest.trimmingCharacters(in: .whitespaces)
            for time in times {
                // An empty line is an instrumental gap.
                result.append(LyricLine(time: time, text: words.isEmpty ? "♪" : words))
            }
        }
        return result.sorted { $0.time < $1.time }
    }

    /// "Song (feat. Someone) - Remastered 2011" -> "Song"
    static func simplify(_ title: String) -> String {
        var cleaned = title
        for marker in [" (feat", " (with", " [feat", " - "] {
            if let range = cleaned.range(of: marker, options: .caseInsensitive) {
                cleaned = String(cleaned[..<range.lowerBound])
            }
        }
        return cleaned.trimmingCharacters(in: .whitespaces)
    }
}
