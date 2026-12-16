import Foundation

/// One line of a service's log, with the time it arrived.
public struct LogLine: Equatable, Sendable {
    /// Its place in the log: it rises with each line for the life of the log, and stays the
    /// same while older lines drop off the front or are cleared.
    public let id: Int
    public let time: Date
    public let text: String
    /// `text` cut into plain runs and web addresses, once, as the line arrives: the drawer
    /// redraws every second, and splitting a whole log each time would cost too much.
    public let parts: [LogPart]

    public init(id: Int = 0, time: Date, text: String) {
        self.id = id
        self.time = time
        self.text = text
        parts = LogPart.split(text)
    }
}

/// A run of a log line: plain text, or an http(s) address that a click copies
/// (`AppModel.copyLogURL(_:)`). Nothing in a log opens or loads.
public enum LogPart: Equatable, Sendable {
    case text(String)
    /// The address, and what VoiceOver reads for its button: "Copy http://localhost:8888/".
    case url(String, label: String)

    /// `text` cut at each http(s) address. An address ends at a space, a control character,
    /// a quote or an angle bracket; punctuation at its end (".", ",", or ")" with no "(" in
    /// it) belongs to the sentence, not the address. A bare "http://" is no address.
    static func split(_ text: String) -> [LogPart] {
        var parts: [LogPart] = []
        func appendText(_ plain: Substring) {
            guard !plain.isEmpty else { return }
            if case .text(let before) = parts.last {
                parts[parts.count - 1] = .text(before + plain)
            } else {
                parts.append(.text(String(plain)))
            }
        }
        var rest = text[...]
        while let match = rest.firstMatch(of: address) {
            var url = rest[match.range]
            while let last = url.last, trailing(last, in: url) { url.removeLast() }
            appendText(rest[..<match.range.lowerBound])
            if url.hasSuffix("://") {
                appendText(url)
            } else {
                parts.append(.url(String(url), label: Strings.Services.copyURL(String(url))))
            }
            rest = rest[url.endIndex...]
        }
        appendText(rest)
        return parts
    }

    /// http:// or https://, any case, then at least one character an address can hold: no
    /// space, control or direction character, quote, backtick or angle bracket.
    nonisolated(unsafe) private static let address =
        #/(?i:https?)://[^\s\x{0}-\x{1F}\x{7F}-\x{9F}"'`<>\u{200E}\u{200F}\u{202A}-\u{202E}\u{2066}-\u{2069}]+/#

    private static func trailing(_ character: Character, in url: Substring) -> Bool {
        switch character {
        case ".", ",", ";", ":", "!", "?": true
        case ")": !url.contains("(")
        case "]": !url.contains("[")
        case "}": !url.contains("{")
        default: false
        }
    }
}

/// A service's log (ADR-001 §7.2; Services spec): stdout and stderr merged, always captured,
/// kept to the last 256 KB. Output arrives in chunks that may cut a line, or a character,
/// in two; a line is stored once it ends.
public struct LogRing: Equatable, Sendable {
    public static let defaultCapacity = 256 * 1024

    public private(set) var lines: [LogLine] = []
    /// Bytes of text held, the measure of the capacity.
    private var size = 0
    /// The start of a line that hasn't ended yet.
    private var partial = Data()
    /// The id of the next line.
    private var nextID = 0
    private let capacity: Int

    public init(capacity: Int = LogRing.defaultCapacity) {
        self.capacity = capacity
    }

    /// Adds raw output from the process.
    public mutating func append(output: Data, at time: Date) {
        partial.append(output)
        while let newline = partial.firstIndex(of: 0x0A) {
            let line = partial[partial.startIndex..<newline]
            add(String(decoding: line, as: UTF8.self), at: time)
            partial = Data(partial[partial.index(after: newline)...])
        }
        // A line with no end, longer than the whole log, is cut here.
        if partial.count > capacity {
            add(String(decoding: partial.prefix(capacity), as: UTF8.self), at: time)
            partial = Data()
        }
    }

    /// Adds a line of HeadsUp's own: `$ npm run dev`, `starting…`, `process exited (code 1)`.
    public mutating func appendLine(_ text: String, at time: Date) {
        flush(at: time)
        add(text, at: time)
    }

    /// Stores an unfinished last line, when the process has exited.
    public mutating func flush(at time: Date) {
        guard !partial.isEmpty else { return }
        add(String(decoding: partial, as: UTF8.self), at: time)
        partial = Data()
    }

    /// Clear, from the log drawer.
    public mutating func clear() {
        lines = []
        size = 0
        partial = Data()
    }

    private mutating func add(_ text: String, at time: Date) {
        let text = text.hasSuffix("\r") ? String(text.dropLast()) : text
        lines.append(LogLine(id: nextID, time: time, text: text))
        nextID += 1
        size += text.utf8.count + 1
        var dropped = 0
        while size > capacity, dropped < lines.count {
            size -= lines[dropped].text.utf8.count + 1
            dropped += 1
        }
        if dropped > 0 { lines.removeFirst(dropped) }
    }

    /// "14:03:27  Listening on :3000"
    public static func format(_ line: LogLine, timeZone: TimeZone = .current) -> String {
        "\(time(line.time, timeZone: timeZone))  \(line.text)"
    }

    /// "14:03:27"
    public static func time(_ date: Date, timeZone: TimeZone = .current) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents(in: timeZone, from: date)
        func two(_ value: Int?) -> String {
            let value = value ?? 0
            return value < 10 ? "0\(value)" : "\(value)"
        }
        return "\(two(parts.hour)):\(two(parts.minute)):\(two(parts.second))"
    }
}
