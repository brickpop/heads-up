/// How a log view that already shows some lines gets to show the log's current lines, without
/// laying the whole log out again on each new line: drop the lines the log dropped from its
/// front, then append the new ones. It starts over only when the two don't line up (after a
/// Clear, or once every line it showed is gone).
///
/// Line ids rise one by one for the life of a log (`LogLine.id`), so a view's lines and the
/// log's line up when the view's are the start of the log's, once the dropped ones are gone.
public struct LogViewPlan: Equatable, Sendable {
    /// Empty the view first; nothing is dropped then.
    public let startOver: Bool
    /// How many lines to drop from the view's front, and the characters they take.
    public let dropLines: Int
    public let dropCharacters: Int
    /// Where the lines to append start, in the log's lines; their count when there are none.
    public let appendFrom: Int

    /// A shown line: its id, and the characters it takes in the view, its line break included
    /// (every line has one but the last).
    public struct Shown: Equatable, Sendable {
        public let id: Int
        public let length: Int

        public init(id: Int, length: Int) {
            self.id = id
            self.length = length
        }
    }

    public init(startOver: Bool, dropLines: Int, dropCharacters: Int, appendFrom: Int) {
        self.startOver = startOver
        self.dropLines = dropLines
        self.dropCharacters = dropCharacters
        self.appendFrom = appendFrom
    }

    /// The plan from the view's lines, oldest first, to the log's line ids, oldest first.
    public static func plan(shown: [Shown], lines: [Int]) -> LogViewPlan {
        guard let first = lines.first, !shown.isEmpty else {
            return LogViewPlan(startOver: !shown.isEmpty, dropLines: 0, dropCharacters: 0, appendFrom: 0)
        }
        let dropped = shown.prefix { $0.id < first }
        let kept = shown.dropFirst(dropped.count)
        // What is left must be the log's first lines; the last shown line can't be dropped on its
        // own, since it has no line break to go with it.
        guard let last = kept.last, kept.count <= lines.count, kept.first?.id == first,
            lines[kept.count - 1] == last.id
        else {
            return LogViewPlan(startOver: true, dropLines: 0, dropCharacters: 0, appendFrom: 0)
        }
        return LogViewPlan(
            startOver: false, dropLines: dropped.count, dropCharacters: dropped.reduce(0) { $0 + $1.length },
            appendFrom: kept.count)
    }
}
