import Foundation

struct Worktree: Equatable {
    let path: String
    let branch: String?
}

struct RepoState: Equatable {
    let root: String
    var branch: String?
    var isLinkedWorktree = false
    var changedFiles = 0
    var ahead = 0
    var behind = 0
    var hasUpstream = false
    var branches: [String] = []
    var worktrees: [Worktree] = []

    var mainCheckout: String? { worktrees.first?.path }
}

enum Repo {
    // Reads .git directly, so the branch shows the instant a folder opens; git itself runs later for the rest.
    static func quickState(for folder: String) -> RepoState? {
        var path = folder
        while path != "/" && !path.isEmpty {
            let dotGit = path + "/.git"
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: dotGit, isDirectory: &isFolder) {
                let gitFolder = isFolder.boolValue ? dotGit : linkedGitFolder(dotGit, root: path)
                return RepoState(root: path, branch: gitFolder.flatMap { branch(gitFolder: $0) }, isLinkedWorktree: !isFolder.boolValue)
            }
            path = (path as NSString).deletingLastPathComponent
        }
        return nil
    }

    static func fullState(for quick: RepoState) -> RepoState {
        guard !isDownloaded(quick.root) else { return quick }
        var state = quick
        if let status = git(["status", "--porcelain=v2", "--branch"], in: quick.root) { read(status: status, into: &state) }
        state.branches = git(["for-each-ref", "--sort=-committerdate", "--format=%(refname:short)", "refs/heads"], in: quick.root)?
            .split(separator: "\n").map(String.init) ?? []
        state.worktrees = git(["worktree", "list", "--porcelain"], in: quick.root).map(worktrees) ?? []
        return state
    }

    static func switchBranch(_ branch: String, in root: String) -> String? {
        guard !isDownloaded(root) else { return "This repo came from a download, so Burrow won't run git in it" }
        let result = run(["switch", branch], in: root)
        return result.succeeded ? nil : result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let gitPath: String = {
        let candidates = ["/Applications/Xcode.app/Contents/Developer/usr/bin/git", "/Library/Developer/CommandLineTools/usr/bin/git",
                          "/opt/homebrew/bin/git"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/usr/bin/git"
    }()

    // A repo's own config can name commands git runs (fsmonitor, filters, hooks), so git never touches one that came from a download.
    private static func isDownloaded(_ root: String) -> Bool {
        [root, root + "/.git", root + "/.git/config"].contains { getxattr($0, "com.apple.quarantine", nil, 0, 0, 0) >= 0 }
    }

    private static func linkedGitFolder(_ dotGitFile: String, root: String) -> String? {
        guard let text = try? String(contentsOfFile: dotGitFile, encoding: .utf8), text.hasPrefix("gitdir: ") else { return nil }
        let path = text.dropFirst("gitdir: ".count).trimmingCharacters(in: .whitespacesAndNewlines)
        return path.hasPrefix("/") ? path : root + "/" + path
    }

    private static func branch(gitFolder: String) -> String? {
        guard let head = try? String(contentsOfFile: gitFolder + "/HEAD", encoding: .utf8) else { return nil }
        let line = head.trimmingCharacters(in: .whitespacesAndNewlines)
        return line.hasPrefix("ref: refs/heads/") ? String(line.dropFirst("ref: refs/heads/".count)) : String(line.prefix(7))
    }

    private static func read(status: String, into state: inout RepoState) {
        for line in status.split(separator: "\n") {
            if line.hasPrefix("# branch.head ") {
                let head = String(line.dropFirst("# branch.head ".count))
                if head != "(detached)" { state.branch = head }
            } else if line.hasPrefix("# branch.upstream ") {
                state.hasUpstream = true
            } else if line.hasPrefix("# branch.ab ") {
                let counts = line.split(separator: " ").suffix(2).map { Int($0.dropFirst()) ?? 0 }
                state.ahead = counts.first ?? 0
                state.behind = counts.last ?? 0
            } else if !line.hasPrefix("#") {
                state.changedFiles += 1
            }
        }
    }

    private static func worktrees(_ porcelain: String) -> [Worktree] {
        porcelain.components(separatedBy: "\n\n").compactMap { block in
            let lines = block.split(separator: "\n")
            guard let path = lines.first(where: { $0.hasPrefix("worktree ") })?.dropFirst("worktree ".count) else { return nil }
            let branch = lines.first { $0.hasPrefix("branch refs/heads/") }?.dropFirst("branch refs/heads/".count)
            return Worktree(path: String(path), branch: branch.map(String.init))
        }
    }

    private static func git(_ arguments: [String], in folder: String) -> String? {
        let result = run(arguments, in: folder)
        return result.succeeded ? result.output : nil
    }

    private static func run(_ arguments: [String], in folder: String) -> (succeeded: Bool, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: gitPath)
        process.arguments = ["-C", folder, "--no-optional-locks", "-c", "core.fsmonitor=false"] + arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        guard (try? process.run()) != nil else { return (false, "git could not start") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus == 0, String(decoding: data, as: UTF8.self))
    }
}
