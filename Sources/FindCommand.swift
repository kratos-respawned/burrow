import Foundation

/// `Burrow find <query>` prints the best matching paths from the saved index, folders ending in "/".
/// Without a query it answers each line of input the same way, with an empty line after each answer, so Hop can keep one running.
enum FindCommand {
    static func run(_ words: [String]) -> Never {
        if words.isEmpty {
            while let line = readLine() { answer(line) }
        } else {
            answer(words.joined(separator: " "))
        }
        exit(0)
    }

    private static let limit = 20
    private static var table: IndexTable?
    private static var loadedFile: ino_t = 0

    private static func answer(_ text: String) {
        let paths = SearchQuery(text).flatMap { query in latestTable().map { matches(for: query, in: $0) } } ?? []
        print((paths + [""]).joined(separator: "\n"))
        fflush(stdout)
    }

    private static func matches(for query: SearchQuery, in table: IndexTable) -> [String] {
        table.bestMatches(for: query, within: nil).lazy
            .map { table.path(of: $0) + (table.flags(of: $0) == .folder ? "/" : "") }
            .filter { access($0, F_OK) == 0 }
            .prefix(limit)
            .map { $0 }
    }

    // Burrow saves by swapping in a new file, so a new inode means a newer index.
    private static func latestTable() -> IndexTable? {
        var info = stat()
        guard stat(SearchIndex.file, &info) == 0, info.st_ino != loadedFile else { return table }
        table = IndexTable.load(from: SearchIndex.file)
        loadedFile = info.st_ino
        return table
    }
}
