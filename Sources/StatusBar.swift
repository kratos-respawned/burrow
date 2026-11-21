import AppKit

final class StatusBar: FilledView {
    var onOpenFolder: (String) -> Void = { _ in }
    var onSwitchBranch: (String) -> Void = { _ in }

    private let row = NSStackView()
    private var parentCrumbs: [NSView] = []
    private lazy var currentCrumb = FlatButton("", target: self, action: #selector(crumbClicked(_:)))
    private let summary = NSTextField(labelWithString: "")
    private let claudeMascot = ClaudeMascot(size: 13)
    private let claudeLabel = NSTextField(labelWithString: "")
    private lazy var branchButton = FlatButton("", symbol: "arrow.triangle.branch", target: self, action: #selector(showBranches))
    private lazy var worktreeButton = FlatButton("", symbol: "square.stack.3d.up", target: self, action: #selector(showWorktrees))
    private let changes = NSTextField(labelWithString: "")
    private lazy var repoDivider = divider()
    private var folder = ""
    private var repo: RepoState?
    private var wanted = Set<NSView>()

    init() {
        super.init(Theme.footer, line: .maxY)
        claudeLabel.lineBreakMode = .byTruncatingTail
        claudeLabel.allowsExpansionToolTips = true
        claudeLabel.setContentCompressionResistancePriority(.init(251), for: .horizontal)
        claudeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true

        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        currentCrumb.isActive = true
        [currentCrumb, gap, claudeMascot, claudeLabel, repoDivider, branchButton, worktreeButton, changes, divider(), summary].forEach(row.addArrangedSubview)
        row.orientation = .horizontal
        row.spacing = 10
        row.setCustomSpacing(6, after: claudeMascot)
        row.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 14)
        row.detachesHiddenViews = true
        row.setClippingResistancePriority(.defaultLow, for: .horizontal)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 36),
        ])
        show(repo: nil)
        show(claude: nil)
    }

    required init?(coder: NSCoder) { nil }

    func show(folder path: String) {
        folder = path
        parentCrumbs.forEach { $0.removeFromSuperview() }
        wanted.subtract(parentCrumbs)
        parentCrumbs = []
        let home = FileLook.home
        let start = path == home || path.hasPrefix(home + "/") ? home : "/"
        var trail = [(title: start == home ? "~" : "Macintosh HD", path: start)]
        for part in path.dropFirst(start.count).split(separator: "/") {
            trail.append((String(part), (trail.last!.path == "/" ? "" : trail.last!.path) + "/" + part))
        }
        currentCrumb.caption = trail.last!.title
        currentCrumb.toolTip = path
        for folder in trail.dropLast() {
            let crumb = FlatButton(folder.title, target: self, action: #selector(crumbClicked(_:)))
            crumb.toolTip = folder.path
            let slash = text("/", color: Theme.border)
            for view in [crumb, slash] {
                row.insertArrangedSubview(view, at: parentCrumbs.count)
                row.setCustomSpacing(0, after: view)
                parentCrumbs.append(view)
                wanted.insert(view)
            }
        }
    }

    func show(summary text: String) {
        summary.attributedStringValue = Theme.label(text, weight: .regular)
    }

    func show(repo state: RepoState?) {
        repo = state
        let visible = state != nil
        want([branchButton, changes, repoDivider], visible)
        want([worktreeButton], visible && ((state?.worktrees.count ?? 0) > 1 || state?.isLinkedWorktree == true))
        guard let state else { return }
        let branch = state.branch ?? "detached"
        branchButton.caption = branch.count > 32 ? branch.prefix(15) + "…" + branch.suffix(16) : branch
        branchButton.toolTip = branch
        let mainName = state.mainCheckout.map { ($0 as NSString).lastPathComponent } ?? "repo"
        worktreeButton.caption = state.isLinkedWorktree ? "worktree of \(mainName)" : "\(state.worktrees.count) worktrees"
        let counts = [state.changedFiles > 0 ? "\(state.changedFiles) changed" : "clean",
                      state.ahead > 0 ? "↑\(state.ahead)" : nil,
                      state.behind > 0 ? "↓\(state.behind)" : nil].compactMap { $0 }.joined(separator: "  ")
        changes.attributedStringValue = Theme.label(counts, weight: .regular, color: state.changedFiles > 0 ? Theme.primary : Theme.muted)
    }

    func show(claude session: ClaudeSession?) {
        want([claudeMascot, claudeLabel], session != nil)
        claudeMascot.isWorking = session?.isWorking == true
        guard let session else { return }
        let busyElsewhere = ClaudeSessions.shared.working.count
        let text = session.isWorking ? "Claude working · \(session.title)"
            : busyElsewhere > 0 ? "Claude idle · \(session.title) · \(busyElsewhere) working elsewhere" : "Claude idle · \(session.title)"
        claudeLabel.attributedStringValue = Theme.label(text, color: session.isWorking ? Theme.primary : Theme.muted)
        claudeMascot.toolTip = text
    }

    private func want(_ views: [NSView], _ isWanted: Bool) {
        if isWanted { wanted.formUnion(views) } else { wanted.subtract(views) }
        needsLayout = true
    }

    // Picks what fits from the bar's own width, like the top bar, so a narrow window drops whole items instead of clipping.
    override func layout() {
        let dropOrder: [[NSView]] = [[claudeLabel], [worktreeButton]] + stride(from: 0, to: parentCrumbs.count, by: 2).map { Array(parentCrumbs[$0..<min($0 + 2, parentCrumbs.count)]) } + [[changes], [claudeMascot]]
        let optional = Set(dropOrder.joined()).union([branchButton, repoDivider])
        var shown = Set(row.arrangedSubviews.filter { !optional.contains($0) || wanted.contains($0) })
        for views in dropOrder where neededWidth(shown) > bounds.width { shown.subtract(views) }
        for view in optional where view.isHidden == shown.contains(view) { view.isHidden = !shown.contains(view) }
        super.layout()
    }

    private func neededWidth(_ shown: Set<NSView>) -> CGFloat {
        let views = row.arrangedSubviews.filter(shown.contains)
        return views.enumerated().reduce(row.edgeInsets.left + row.edgeInsets.right) { total, pair in
            let width = pair.element === claudeLabel ? 120 : pair.element.fittingSize.width
            let custom = row.customSpacing(after: pair.element)
            let spacing = pair.offset == views.count - 1 ? 0 : custom == NSStackView.useDefaultSpacing ? row.spacing : custom
            return total + width + spacing
        }
    }

    @objc private func crumbClicked(_ sender: FlatButton) {
        guard let path = sender.toolTip, path != folder else { return }
        onOpenFolder(path)
    }

    @objc private func showBranches() {
        guard let repo else { return }
        let menu = NSMenu()
        for branch in repo.branches.prefix(40) {
            let item = NSMenuItem(title: branch, action: #selector(branchPicked(_:)), keyEquivalent: "")
            item.target = self
            item.state = branch == repo.branch ? .on : .off
            item.representedObject = branch
            menu.addItem(item)
        }
        if repo.branches.isEmpty { menu.addItem(withTitle: "Loading branches…", action: nil, keyEquivalent: "") }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: branchButton.bounds.height + 4), in: branchButton)
    }

    @objc private func showWorktrees() {
        guard let repo else { return }
        let menu = NSMenu()
        for worktree in repo.worktrees {
            let title = FileLook.shortPath(worktree.path) + (worktree.branch.map { "  ·  " + $0 } ?? "")
            let item = NSMenuItem(title: title, action: #selector(worktreePicked(_:)), keyEquivalent: "")
            item.target = self
            item.state = worktree.path == repo.root ? .on : .off
            item.representedObject = worktree.path
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: worktreeButton.bounds.height + 4), in: worktreeButton)
    }

    @objc private func branchPicked(_ item: NSMenuItem) {
        guard let branch = item.representedObject as? String, branch != repo?.branch else { return }
        onSwitchBranch(branch)
    }

    @objc private func worktreePicked(_ item: NSMenuItem) {
        guard let worktree = item.representedObject as? String, let repo else { return }
        let samePlace = worktree + folder.dropFirst(repo.root.count)
        onOpenFolder(FileManager.default.fileExists(atPath: samePlace) ? samePlace : worktree)
    }

    private func text(_ string: String, color: NSColor) -> NSTextField {
        let label = NSTextField(labelWithString: string)
        label.font = Theme.mono(11)
        label.textColor = color
        return label
    }

    private func divider() -> NSView {
        let line = FilledView(Theme.border)
        line.widthAnchor.constraint(equalToConstant: 1).isActive = true
        line.heightAnchor.constraint(equalToConstant: 16).isActive = true
        return line
    }
}
