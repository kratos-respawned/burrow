import Foundation

struct TypeSelect {
    private var typed = ""
    private var lastKey = Date.distantPast
    private let pause: TimeInterval = 1

    func isTyping(at now: Date = Date()) -> Bool {
        !typed.isEmpty && now.timeIntervalSince(lastKey) < pause
    }

    // Repeating one letter cycles through its matches like Windows Explorer; a longer prefix refines from the current item.
    mutating func index(typing key: String, count: Int, current: Int?, at now: Date = Date(), name: (Int) -> String) -> Int? {
        if !isTyping(at: now) { typed = "" }
        typed += key
        lastKey = now
        guard count > 0, let first = typed.first else { return nil }
        let cycles = typed.allSatisfy { $0.lowercased() == first.lowercased() }
        let prefix = cycles ? String(first) : typed
        let start = cycles ? (current.map { $0 + 1 } ?? 0) : (current ?? 0)
        return (0..<count).lazy.map { (start + $0) % count }.first { index in
            name(index).range(of: prefix, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    static func isTypeable(_ text: String) -> Bool {
        guard let scalar = text.unicodeScalars.first, text.unicodeScalars.count == 1 else { return false }
        return !CharacterSet.controlCharacters.contains(scalar) && !(0xF700...0xF8FF).contains(scalar.value)
    }
}
