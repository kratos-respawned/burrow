import Foundation

let tree = NSTemporaryDirectory() + "burrow-check-\(getpid())"
for file in ["src/UserService.ts", "src/user-list.tsx", "src/deep/userServiceHelper.ts", "node_modules/left-pad/user.js",
             "README.md", "Burrow.app/Contents/Info.plist"] {
    let path = tree + "/" + file
    try! FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: path, contents: Data())
}
defer { try? FileManager.default.removeItem(atPath: tree) }

var config = Config()
config.skippedPaths = []
let rules = SkipRules(config)
let columns = Crawler(rules: rules) { _ in }.crawl(roots: [tree])
let saved = tree + "/.index"
try! IndexTable.write(columns, lastEventId: 42, rulesHash: rules.hash, to: saved)
let table = IndexTable.load(from: saved)!
precondition(table.lastEventId == 42 && table.count == columns.count, "index did not round-trip")

func paths(named text: String) -> [String] {
    let query = SearchQuery(text)!
    return table.withViews { views in
        views.flatMap { view in
            (0..<view.count).compactMap { local -> (String, Int32)? in
                guard view.parents[local] != IndexTable.noParent, let score = NameMatch.score(query.name, view.name(local)) else { return nil }
                return (table.path(of: UInt32(view.firstId + local)), score)
            }
        }
    }.sorted { $0.1 > $1.1 }.map { String($0.0.dropFirst(tree.count + 1)) }
}

let indexed = Set((0..<table.count).map { table.path(of: UInt32($0)) })
precondition(indexed.contains(tree + "/node_modules"), "skipped folders should still be findable themselves")
precondition(!indexed.contains(tree + "/node_modules/left-pad"), "node_modules contents must not be indexed")
precondition(indexed.contains(tree + "/Burrow.app") && !indexed.contains(tree + "/Burrow.app/Contents"), "packages are one entry")

let user = paths(named: "user")
precondition(user.first == "src/user-list.tsx", "prefix match should win, got \(user)")
precondition(Array(paths(named: "usersvc").prefix(1)) == ["src/UserService.ts"], "scattered match should find UserService.ts")
precondition(paths(named: "service").first == "src/UserService.ts", "camel hump should beat a plain substring")
precondition(paths(named: "zzz").isEmpty)

let readme = table.folderIds(for: [tree + "/src"])[tree + "/src"]!
let srcChildren = table.children(of: [readme])[readme]!
precondition(srcChildren.count == 3, "src should have 3 children, got \(srcChildren.count)")
table.remove(readme)
let added = table.append(name: "notes.md", parent: 0, flags: [], modified: 0)
precondition(!table.isAlive(srcChildren[0]) && table.isAlive(added), "removing a folder hides what is inside it")
let compacted = table.compacted()
precondition(compacted.count == columns.count - 5 + 1, "compaction keeps live entries only, got \(compacted.count)")
let names = ["alpha", "hello", "Help", "hive", "zed"]
var typing = TypeSelect()
let t0 = Date()
func typed(_ key: String, current: Int?, after seconds: Double) -> Int? {
    typing.index(typing: key, count: names.count, current: current, at: t0 + seconds) { names[$0] }
}
precondition(typed("h", current: nil, after: 0) == 1, "first h selects hello")
precondition(typed("h", current: 1, after: 0.3) == 2, "h again moves to Help")
precondition(typed("h", current: 2, after: 0.6) == 3, "and then hive")
precondition(typed("h", current: 3, after: 0.9) == 1, "and wraps to hello")
precondition(typed("h", current: 0, after: 5) == 1 && typed("e", current: 1, after: 5.2) == 1, "he keeps hello")
precondition(typed("l", current: 1, after: 5.4) == 1 && typed("p", current: 1, after: 5.6) == 2, "help refines to Help")
precondition(typed("q", current: 2, after: 9) == nil, "no match leaves selection alone")

print("index ok")
