import Foundation

/// A comma-separated table, read the way spreadsheets write it: quoted fields may hold
/// commas, line breaks and doubled quotes. Notion exports each database as one.
public struct CSVTable: Equatable, Sendable {
    public var header: [String]
    public var rows: [[String]]

    public init(header: [String], rows: [[String]]) {
        self.header = header
        self.rows = rows
    }

    /// Reads CSV text. The first record is the header; rows are padded or cut to its width and
    /// rows with nothing in them are dropped.
    public init(text: String) {
        var records: [[String]] = []
        var record: [String] = []
        var field = ""
        var inQuotes = false
        var characters = text.unicodeScalars.makeIterator()
        var pending: Unicode.Scalar?

        func next() -> Unicode.Scalar? {
            if let scalar = pending { pending = nil; return scalar }
            return characters.next()
        }

        while let scalar = next() {
            if inQuotes {
                if scalar == "\"" {
                    let following = next()
                    if following == "\"" {
                        field.unicodeScalars.append("\"")
                    } else {
                        inQuotes = false
                        pending = following
                    }
                } else {
                    field.unicodeScalars.append(scalar)
                }
                continue
            }
            switch scalar {
            case "\"" where field.isEmpty:
                inQuotes = true
            case ",":
                record.append(field)
                field = ""
            case "\r":
                let following = next()
                if following != "\n" { pending = following }
                record.append(field)
                records.append(record)
                record = []
                field = ""
            case "\n":
                record.append(field)
                records.append(record)
                record = []
                field = ""
            case "\u{FEFF}" where records.isEmpty && record.isEmpty && field.isEmpty:
                continue
            default:
                field.unicodeScalars.append(scalar)
            }
        }
        if !field.isEmpty || !record.isEmpty {
            record.append(field)
            records.append(record)
        }

        let header = (records.first ?? []).map { $0.trimmingCharacters(in: .whitespaces) }
        let width = header.count
        self.header = header
        self.rows = records.dropFirst().compactMap { row in
            guard row.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return nil }
            var cells = Array(row.prefix(width))
            if cells.count < width { cells += Array(repeating: "", count: width - cells.count) }
            return cells
        }
    }

    /// The values of one column, top to bottom.
    public func column(_ index: Int) -> [String] {
        rows.map { index < $0.count ? $0[index] : "" }
    }
}
