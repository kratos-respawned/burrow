import Foundation

extension IndexTable {
    private struct Candidate {
        let id: UInt32
        var score: Int32
    }

    private static let candidatesPerSlice = 400

    func bestMatches(for query: SearchQuery, within scope: UInt32?) -> [UInt32] {
        let candidates = withViews { views in views.flatMap { topMatches(query, in: $0, scope: scope) } }
        let now = UInt32(Date().timeIntervalSince1970)
        return candidates
            .map { Candidate(id: $0.id, score: $0.score + Self.recencyBonus(modified(of: $0.id), now: now) - Int32(depth(of: $0.id) * 4)) }
            .sorted { $0.score > $1.score }
            .map(\.id)
    }

    private func topMatches(_ query: SearchQuery, in view: ColumnView, scope: UInt32?) -> [Candidate] {
        guard view.count > 0 else { return [] }
        let slices = ProcessInfo.processInfo.activeProcessorCount * 4
        let sliceSize = (view.count + slices - 1) / slices
        let found = Locked([Candidate]())
        query.name.withUnsafeBufferPointer { name in
            DispatchQueue.concurrentPerform(iterations: slices) { slice in
                let start = slice * sliceSize, end = min(start + sliceSize, view.count)
                guard start < end else { return }
                var best: [Candidate] = []
                var worst = Int32.min
                for local in start..<end {
                    guard view.parents[local] != Self.noParent, let score = NameMatch.score(name, view.name(local)) else { continue }
                    guard best.count < Self.candidatesPerSlice || score > worst else { continue }
                    let id = UInt32(view.firstId + local)
                    guard isAlive(id), passes(query, scope: scope, id: id) else { continue }
                    if best.count < Self.candidatesPerSlice {
                        best.append(Candidate(id: id, score: score))
                    } else if let weakest = best.indices.min(by: { best[$0].score < best[$1].score }) {
                        best[weakest] = Candidate(id: id, score: score)
                    }
                    if best.count == Self.candidatesPerSlice { worst = best.lazy.map(\.score).min() ?? .min }
                }
                found.withLock { $0.append(contentsOf: best) }
            }
        }
        return found.withLock { $0 }
    }

    private func passes(_ query: SearchQuery, scope: UInt32?, id: UInt32) -> Bool {
        guard scope != nil || !query.folders.isEmpty else { return true }
        var unmatched = query.folders, insideScope = scope == nil
        var current = parent(of: id)
        while current != Self.noParent {
            if current == scope { insideScope = true }
            if !unmatched.isEmpty {
                let folderName = Array(name(of: current).utf8)
                unmatched.removeAll { term in folderName.withUnsafeBufferPointer { NameMatch.contains(term, $0) } }
            }
            current = parent(of: current)
        }
        return insideScope && unmatched.isEmpty
    }

    private static func recencyBonus(_ modified: UInt32, now: UInt32) -> Int32 {
        let age = now > modified ? now - modified : 0
        if age < 86_400 { return 60 }
        if age < 7 * 86_400 { return 40 }
        if age < 30 * 86_400 { return 20 }
        return 0
    }
}
