struct SearchQuery {
    let name: [UInt8]
    let folders: [[UInt8]]

    init?(_ text: String) {
        let terms = text.lowercased().split { $0 == " " || $0 == "/" }.map { Array($0.utf8) }
        guard let last = terms.last else { return nil }
        name = last
        folders = terms.dropLast()
    }
}

enum NameMatch {
    static let exact: Int32 = 2000
    static let prefix: Int32 = 1000
    static let wordStart: Int32 = 800
    static let substring: Int32 = 500
    static let scattered: Int32 = 300

    static func score(_ query: [UInt8], _ name: UnsafeBufferPointer<UInt8>) -> Int32? {
        query.withUnsafeBufferPointer { score($0, name) }
    }

    static func score(_ query: UnsafeBufferPointer<UInt8>, _ name: UnsafeBufferPointer<UInt8>) -> Int32? {
        let wanted = query.count, length = name.count
        guard wanted > 0, wanted <= length else { return nil }
        let penalty = Int32(min(length, 200))
        var found: Int32?
        var start = 0
        while start <= length - wanted {
            if lower(name[start]) == query[0] && matches(query, name, at: start) {
                if start == 0 { return (wanted == length ? exact : prefix) - penalty }
                if isWordStart(name, start) { return wordStart - penalty }
                if found == nil { found = substring - penalty }
            }
            start += 1
        }
        if let found { return found }
        guard wanted >= 3, let gaps = scatteredGaps(query, name) else { return nil }
        return scattered - Int32(min(gaps, 90)) - penalty
    }

    static func contains(_ query: [UInt8], _ name: UnsafeBufferPointer<UInt8>) -> Bool {
        guard query.count <= name.count else { return false }
        return query.withUnsafeBufferPointer { query in
            (0...(name.count - query.count)).contains { matches(query, name, at: $0) }
        }
    }

    @inline(__always)
    static func lower(_ byte: UInt8) -> UInt8 {
        byte >= 65 && byte <= 90 ? byte | 0x20 : byte
    }

    @inline(__always)
    private static func matches(_ query: UnsafeBufferPointer<UInt8>, _ name: UnsafeBufferPointer<UInt8>, at start: Int) -> Bool {
        var index = 0
        while index < query.count {
            if lower(name[start + index]) != query[index] { return false }
            index += 1
        }
        return true
    }

    private static func isWordStart(_ name: UnsafeBufferPointer<UInt8>, _ index: Int) -> Bool {
        let previous = name[index - 1], current = name[index]
        let previousIsWord = isAlphanumeric(previous)
        let camelHump = current >= 65 && current <= 90 && previous >= 97 && previous <= 122
        return !previousIsWord || camelHump
    }

    private static func isAlphanumeric(_ byte: UInt8) -> Bool {
        (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122) || byte >= 128
    }

    private static func scatteredGaps(_ query: UnsafeBufferPointer<UInt8>, _ name: UnsafeBufferPointer<UInt8>) -> Int? {
        var wanted = 0, gaps = 0
        for byte in name {
            if lower(byte) == query[wanted] {
                wanted += 1
                if wanted == query.count { return gaps }
            } else if wanted > 0 {
                gaps += 1
            }
        }
        return nil
    }
}
