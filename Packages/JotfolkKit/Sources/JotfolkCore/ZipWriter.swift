import Foundation

/// Writes a ZIP archive: a project's files, to share or to open on a Mac.
///
/// Files are stored as they are (no compression), which every unzipper reads and keeps this
/// type pure; a project's text is small. Names are UTF-8, so "Página.md" survives. `ZipReader`
/// reads what this writes.
public struct ZipWriter: Sendable {
    private var body = Data()
    private var directory = Data()
    private var count = 0
    private var folders = Set<String>()
    private let stamp: (time: UInt16, date: UInt16)

    /// Whether folders get entries of their own (Office files go without).
    private let listsFolders: Bool

    public init(date: Date = .now, calendar: Calendar = Calendar(identifier: .gregorian), listsFolders: Bool = true) {
        self.listsFolders = listsFolders
        stamp = Self.dosStamp(date, calendar: calendar)
    }

    /// Adds a file; its folders are added first, once.
    public mutating func add(_ path: String, _ data: Data) {
        let parts = path.split(separator: "/").map(String.init)
        guard !parts.isEmpty else { return }
        var folder = ""
        for part in listsFolders ? parts.dropLast() : [] {
            folder += part + "/"
            if folders.insert(folder).inserted { addEntry(folder, Data()) }
        }
        addEntry(parts.joined(separator: "/"), data)
    }

    public mutating func add(_ path: String, text: String) {
        add(path, Data(text.utf8))
    }

    /// The finished archive.
    public func archive() -> Data {
        var data = body
        let offset = UInt32(truncatingIfNeeded: body.count)
        data.append(directory)
        // End of central directory.
        data.append(le32: 0x0605_4b50)
        data.append(le16: 0)
        data.append(le16: 0)
        data.append(le16: UInt16(truncatingIfNeeded: count))
        data.append(le16: UInt16(truncatingIfNeeded: count))
        data.append(le32: UInt32(truncatingIfNeeded: directory.count))
        data.append(le32: offset)
        data.append(le16: 0)
        return data
    }

    private mutating func addEntry(_ name: String, _ data: Data) {
        let nameData = Data(name.utf8)
        let crc = Self.crc32(data)
        let size = UInt32(truncatingIfNeeded: data.count)
        let offset = UInt32(truncatingIfNeeded: body.count)
        let flags: UInt16 = 1 << 11 // names in UTF-8

        body.append(le32: 0x0403_4b50)
        body.append(le16: 20)
        body.append(le16: flags)
        body.append(le16: 0) // stored
        body.append(le16: stamp.time)
        body.append(le16: stamp.date)
        body.append(le32: crc)
        body.append(le32: size)
        body.append(le32: size)
        body.append(le16: UInt16(truncatingIfNeeded: nameData.count))
        body.append(le16: 0)
        body.append(nameData)
        body.append(data)

        directory.append(le32: 0x0201_4b50)
        directory.append(le16: 0x031E) // made by: Unix, ZIP 3.0
        directory.append(le16: 20)
        directory.append(le16: flags)
        directory.append(le16: 0)
        directory.append(le16: stamp.time)
        directory.append(le16: stamp.date)
        directory.append(le32: crc)
        directory.append(le32: size)
        directory.append(le32: size)
        directory.append(le16: UInt16(truncatingIfNeeded: nameData.count))
        directory.append(le16: 0)
        directory.append(le16: 0)
        directory.append(le16: 0)
        directory.append(le16: 0)
        // Unix permissions: folders 755, files 644.
        let mode: UInt32 = name.hasSuffix("/") ? 0o040755 : 0o100644
        directory.append(le32: (mode << 16) | (name.hasSuffix("/") ? 0x10 : 0))
        directory.append(le32: offset)
        directory.append(nameData)
        count += 1
    }

    // MARK: - Helpers

    private static func dosStamp(_ date: Date, calendar: Calendar) -> (time: UInt16, date: UInt16) {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(0, (parts.year ?? 1980) - 1980)
        let time = UInt16(((parts.hour ?? 0) << 11) | ((parts.minute ?? 0) << 5) | ((parts.second ?? 0) / 2))
        let day = UInt16((min(year, 127) << 9) | ((parts.month ?? 1) << 5) | (parts.day ?? 1))
        return (time, day)
    }

    private static let crcTable: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 { value = (value & 1) != 0 ? (0xEDB8_8320 ^ (value >> 1)) : (value >> 1) }
        return value
    }

    public static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    mutating func append(le16 value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func append(le32 value: UInt32) {
        for shift in stride(from: 0, to: 32, by: 8) { append(UInt8((value >> UInt32(shift)) & 0xFF)) }
    }
}
