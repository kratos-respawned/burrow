import Darwin

struct DiskEntry {
    let name: String
    let isFolder: Bool
    let isSymlink: Bool
    let isHidden: Bool
    let size: Int64
    let modified: Double
}

// getattrlistbulk instead of FileManager: one syscall returns a whole batch with sizes and dates, no stat per file.
enum FolderReader {
    static func entries(in path: String) -> [DiskEntry] {
        let folder = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard folder >= 0 else { return [] }
        defer { close(folder) }
        return entries(inOpenFolder: folder)
    }

    static func entries(inOpenFolder folder: Int32) -> [DiskEntry] {
        var request = attributeRequest
        var result: [DiskEntry] = []
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 8)
        defer { buffer.deallocate() }
        while true {
            let count = getattrlistbulk(folder, &request, buffer, bufferSize, UInt64(FSOPT_PACK_INVAL_ATTRS))
            guard count > 0 else { break }
            var record = buffer
            for _ in 0..<count {
                let length = Int(record.load(as: UInt32.self))
                if let entry = parse(record) { result.append(entry) }
                record += length
            }
        }
        return result
    }

    private static let bufferSize = 256 * 1024

    private static let attributeRequest: attrlist = {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(bitPattern: Int32(bitPattern: ATTR_CMN_RETURNED_ATTRS))
            | attrgroup_t(ATTR_CMN_NAME | ATTR_CMN_OBJTYPE | ATTR_CMN_MODTIME | ATTR_CMN_FLAGS)
        request.fileattr = attrgroup_t(ATTR_FILE_DATALENGTH)
        return request
    }()

    private static func parse(_ record: UnsafeMutableRawPointer) -> DiskEntry? {
        var field = record + MemoryLayout<UInt32>.size + MemoryLayout<attribute_set_t>.size
        let nameField = field
        let nameReference = field.loadUnaligned(as: attrreference_t.self)
        field += MemoryLayout<attrreference_t>.size
        let type = field.loadUnaligned(as: fsobj_type_t.self)
        field += MemoryLayout<fsobj_type_t>.size
        let modified = field.loadUnaligned(as: timespec.self)
        field += MemoryLayout<timespec>.size
        let flags = field.loadUnaligned(as: UInt32.self)
        field += MemoryLayout<UInt32>.size
        let size = field.loadUnaligned(as: off_t.self)

        let namePointer = (nameField + Int(nameReference.attr_dataoffset)).assumingMemoryBound(to: CChar.self)
        let name = String(cString: namePointer)
        guard name != "." && name != ".." else { return nil }
        return DiskEntry(name: name,
                         isFolder: type == VDIR.rawValue,
                         isSymlink: type == VLNK.rawValue,
                         isHidden: name.hasPrefix(".") || flags & UInt32(UF_HIDDEN) != 0,
                         size: Int64(size),
                         modified: Double(modified.tv_sec) + Double(modified.tv_nsec) / 1e9)
    }
}
