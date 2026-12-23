import Foundation

/// Reads the files inside a ZIP archive, such as the one Notion exports.
///
/// It reads the archive's central directory and gives each file's bytes on request, so a big
/// export (memory-mapped from disk) is never decompressed all at once. Files are either stored
/// as they are or compressed with Deflate; Deflate is undone by the `inflate` function the
/// caller passes (Apple's Compression framework in the app), which keeps this type pure and
/// testable anywhere. ZIP64 archives, for exports over 4 GB or 65,535 files, are read too.
public struct ZipReader: Sendable {
    public struct Entry: Sendable, Hashable {
        /// The file's path inside the archive, with "/" between folders.
        public var path: String
        /// 0 = stored, 8 = Deflate.
        public var method: UInt16
        public var compressedSize: Int
        public var size: Int
        var localHeaderOffset: Int
        public var isEncrypted: Bool

        public var isDirectory: Bool { path.hasSuffix("/") }
    }

    public enum Failure: Error, Equatable, Sendable {
        /// Not a ZIP archive, or one cut short.
        case notAnArchive
        /// The archive is damaged where this entry's data should be.
        case damaged(String)
        /// Locked with a password.
        case encrypted(String)
        /// Compressed in a way other than Deflate.
        case unsupported(String)
    }

    /// Undoes Deflate: the compressed bytes and the size they expand to.
    public typealias Inflate = @Sendable (_ compressed: Data, _ expectedSize: Int) throws -> Data

    public let entries: [Entry]
    private let data: Data

    public init(data: Data) throws {
        self.data = data
        self.entries = try Self.readDirectory(in: data)
    }

    /// The files in the archive, without folders.
    public var files: [Entry] { entries.filter { !$0.isDirectory } }

    /// The bytes of one file.
    public func contents(of entry: Entry, inflate: Inflate) throws -> Data {
        guard !entry.isEncrypted else { throw Failure.encrypted(entry.path) }
        let header = entry.localHeaderOffset
        guard Self.u32(data, header) == 0x0403_4b50,
              let nameLength = Self.u16(data, header + 26),
              let extraLength = Self.u16(data, header + 28)
        else { throw Failure.damaged(entry.path) }
        let start = header + 30 + Int(nameLength) + Int(extraLength)
        guard start >= 0, start + entry.compressedSize <= data.count else { throw Failure.damaged(entry.path) }
        let compressed = data.subdata(in: (data.startIndex + start)..<(data.startIndex + start + entry.compressedSize))
        switch entry.method {
        case 0:
            return compressed
        case 8:
            if entry.size == 0 { return Data() }
            let result = try inflate(compressed, entry.size)
            guard result.count == entry.size else { throw Failure.damaged(entry.path) }
            return result
        default:
            throw Failure.unsupported(entry.path)
        }
    }

    // MARK: - Directory

    private static func readDirectory(in data: Data) throws -> [Entry] {
        guard data.count >= 22, let end = endRecord(in: data) else { throw Failure.notAnArchive }
        guard var count = u16(data, end + 10).map(Int.init),
              var size = u32(data, end + 12).map(Int.init),
              var offset = u32(data, end + 16).map(Int.init)
        else { throw Failure.notAnArchive }

        // ZIP64: the real numbers live in another record, found through a locator just before.
        if count == 0xFFFF || size == 0xFFFF_FFFF || offset == 0xFFFF_FFFF,
           end >= 20, u32(data, end - 20) == 0x0706_4b50,
           // A damaged file can say any number here: none past the file's own end is one to go to.
           let record = u64(data, end - 12).flatMap({ $0 < UInt64(data.count) ? Int($0) : nil }),
           u32(data, record) == 0x0606_4b50,
           let count64 = u64(data, record + 32), let size64 = u64(data, record + 40), let offset64 = u64(data, record + 48) {
            guard max(count64, size64, offset64) <= UInt64(data.count) else { throw Failure.notAnArchive }
            count = Int(count64)
            size = Int(size64)
            offset = Int(offset64)
        }
        guard offset >= 0, size >= 0, offset + size <= data.count else { throw Failure.notAnArchive }

        var entries: [Entry] = []
        entries.reserveCapacity(min(count, 100_000))
        var cursor = offset
        for _ in 0..<count {
            guard u32(data, cursor) == 0x0201_4b50,
                  let flags = u16(data, cursor + 8),
                  let method = u16(data, cursor + 10),
                  var compressed = u32(data, cursor + 20).map(UInt64.init),
                  var expanded = u32(data, cursor + 24).map(UInt64.init),
                  let nameLength = u16(data, cursor + 28).map(Int.init),
                  let extraLength = u16(data, cursor + 30).map(Int.init),
                  let commentLength = u16(data, cursor + 32).map(Int.init),
                  var local = u32(data, cursor + 42).map(UInt64.init),
                  cursor + 46 + nameLength + extraLength <= data.count
            else { throw Failure.notAnArchive }
            let nameStart = data.startIndex + cursor + 46
            let nameBytes = data.subdata(in: nameStart..<(nameStart + nameLength))
            // Bit 11 says UTF-8; older tools wrote the DOS code page, close enough to Latin-1.
            let path = (flags & 0x0800 != 0 ? String(data: nameBytes, encoding: .utf8) : nil)
                ?? String(data: nameBytes, encoding: .utf8)
                ?? String(data: nameBytes, encoding: .isoLatin1)
                ?? ""

            // ZIP64 sizes and offset, in that order, for each field that overflowed.
            var extra = cursor + 46 + nameLength
            let extraEnd = extra + extraLength
            while extra + 4 <= extraEnd, let id = u16(data, extra), let length = u16(data, extra + 2).map(Int.init) {
                if id == 0x0001 {
                    var field = extra + 4
                    if expanded == 0xFFFF_FFFF, let value = u64(data, field) { expanded = value; field += 8 }
                    if compressed == 0xFFFF_FFFF, let value = u64(data, field) { compressed = value; field += 8 }
                    if local == 0xFFFF_FFFF, let value = u64(data, field) { local = value }
                }
                extra += 4 + length
            }

            // Nothing in the archive is bigger than it, nor starts after it; and what it expands to fits in a number.
            guard compressed <= UInt64(data.count), local <= UInt64(data.count), expanded <= UInt64(Int32.max) * 1024 else { throw Failure.notAnArchive }
            entries.append(Entry(
                path: path.replacingOccurrences(of: "\\", with: "/"),
                method: method,
                compressedSize: Int(compressed),
                size: Int(expanded),
                localHeaderOffset: Int(local),
                isEncrypted: flags & 0x0001 != 0
            ))
            cursor += 46 + nameLength + extraLength + commentLength
        }
        return entries
    }

    /// The end-of-directory record, searched from the end past any archive comment.
    private static func endRecord(in data: Data) -> Int? {
        let lowest = max(0, data.count - 22 - 0xFFFF)
        var position = data.count - 22
        while position >= lowest {
            if u32(data, position) == 0x0605_4b50 { return position }
            position -= 1
        }
        return nil
    }

    // MARK: - Little-endian numbers

    static func u16(_ data: Data, _ offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= data.count else { return nil }
        let i = data.startIndex + offset
        return UInt16(data[i]) | UInt16(data[i + 1]) << 8
    }

    static func u32(_ data: Data, _ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        let i = data.startIndex + offset
        return UInt32(data[i]) | UInt32(data[i + 1]) << 8 | UInt32(data[i + 2]) << 16 | UInt32(data[i + 3]) << 24
    }

    static func u64(_ data: Data, _ offset: Int) -> UInt64? {
        guard let low = u32(data, offset), let high = u32(data, offset + 4) else { return nil }
        return UInt64(low) | UInt64(high) << 32
    }
}
