import Foundation
import SQLite3

/// Runs SQL over the person's tables, copied into a database in memory: whatever it does, the
/// real data doesn't change. It can't open files, and it's cut off if it takes too long.
public enum CodeSQL {
    private static let keepsCopy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public static func run(_ job: CodeJob, seconds: Double = 5) -> CodeResult {
        var handle: OpaquePointer?
        guard sqlite3_open(":memory:", &handle) == SQLITE_OK, let db = handle else { return CodeResult(outputs: [CodeOutput(kind: .error, text: "SQL")]) }
        defer { sqlite3_close_v2(db) }

        for (name, table) in job.tables { load(table, as: name, into: db) }
        if let source = job.source, job.tables[source] != nil {
            for alias in ["data", "datos"] where !job.tables.keys.contains(where: { $0.lowercased() == alias }) {
                sqlite3_exec(db, "CREATE VIEW \(quoted(alias)) AS SELECT * FROM \(quoted(source))", nil, nil, nil)
            }
        }
        // Set once the data is in: from here on, only what the note says.
        sqlite3_set_authorizer(db, { _, action, _, _, _, _ in
            action == SQLITE_ATTACH || action == SQLITE_DETACH || action == SQLITE_PRAGMA ? SQLITE_DENY : SQLITE_OK
        }, nil)
        let end = UnsafeMutablePointer<Double>.allocate(capacity: 1)
        end.pointee = ProcessInfo.processInfo.systemUptime + seconds
        defer { end.deallocate() }
        sqlite3_progress_handler(db, 2000, { end in
            ProcessInfo.processInfo.systemUptime > (end?.assumingMemoryBound(to: Double.self).pointee ?? 0) ? 1 : 0
        }, end)

        var outputs: [CodeOutput] = []
        var ran = 0
        job.code.withCString { start in
            var rest: UnsafePointer<CChar>? = start
            while let sql = rest, sql.pointee != 0, outputs.count < CodeOutput.maxOutputs {
                var statement: OpaquePointer?
                var tail: UnsafePointer<CChar>?
                guard sqlite3_prepare_v2(db, sql, -1, &statement, &tail) == SQLITE_OK else {
                    // Where SQLite points, else the missing name, else where the statement starts.
                    let text = String(cString: sql)
                    let name = String(cString: sqlite3_errmsg(db)).components(separatedBy: ": ").last ?? ""
                    let place = text.range(of: name)?.lowerBound ?? text.firstIndex { !$0.isWhitespace } ?? text.startIndex
                    let pointed = Int(sqlite3_error_offset(db))
                    let offset = pointed >= 0 ? pointed : text[..<place].utf8.count
                    let before = String(decoding: UnsafeBufferPointer(start: start, count: sql - start + offset).map { UInt8(bitPattern: $0) }, as: UTF8.self)
                    outputs.append(CodeOutput(kind: .error, text: explained(db, job), line: before.count { $0 == "\n" } + 1))
                    return
                }
                rest = tail
                guard let statement else { continue }
                defer { sqlite3_finalize(statement) }
                ran += 1
                let count = sqlite3_column_count(statement)
                let columns = (0..<count).map { String(cString: sqlite3_column_name(statement, $0)) }
                var rows: [[RunValue]] = []
                var more = 0
                var state = sqlite3_step(statement)
                while state == SQLITE_ROW {
                    if rows.count < CodeOutput.maxRows { rows.append((0..<count).map { value(statement, $0) }) } else { more += 1 }
                    state = sqlite3_step(statement)
                }
                guard state == SQLITE_DONE else {
                    outputs.append(CodeOutput(kind: .error, text: state == SQLITE_INTERRUPT ? tooLong(job) : explained(db, job)))
                    return
                }
                if count > 0 { outputs.append(CodeOutput(kind: .table, columns: columns, rows: rows, more: more > 0 ? more : nil)) }
            }
        }
        if outputs.isEmpty, ran > 0 { outputs.append(CodeOutput(kind: .text, text: job.spanish ? "Hecho." : "Done.")) }
        return CodeResult(outputs: outputs)
    }

    public static func tooLong(_ job: CodeJob) -> String {
        job.spanish ? "Tardaba demasiado y se ha parado. ¿Hay algo que se repite sin fin?" : "It took too long and was stopped. Does something repeat forever?"
    }

    private static func explained(_ db: OpaquePointer, _ job: CodeJob) -> String {
        let message = String(cString: sqlite3_errmsg(db))
        guard message.hasPrefix("no such table: ") else { return message }
        let name = message.dropFirst("no such table: ".count)
        let known = job.names.prefix(8).map { "\"\($0)\"" }.joined(separator: ", ")
        return job.spanish ? "No encuentro «\(name)». Tienes: \(known)" : "There's no “\(name)”. You have: \(known)"
    }

    private static func quoted(_ name: String) -> String { "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

    private static func load(_ table: CodeJob.Table, as name: String, into db: OpaquePointer) {
        guard !table.columns.isEmpty else { return }
        // Without types, each value keeps its own: a number stays a number.
        sqlite3_exec(db, "CREATE TABLE \(quoted(name)) (\(table.columns.map(quoted).joined(separator: ", ")))", nil, nil, nil)
        var insert: OpaquePointer?
        let marks = Array(repeating: "?", count: table.columns.count).joined(separator: ",")
        guard sqlite3_prepare_v2(db, "INSERT INTO \(quoted(name)) VALUES (\(marks))", -1, &insert, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(insert) }
        sqlite3_exec(db, "BEGIN", nil, nil, nil)
        for row in table.rows {
            for index in table.columns.indices {
                let place = Int32(index + 1)
                switch index < row.count ? row[index] : .null {
                case .null: sqlite3_bind_null(insert, place)
                case .bool(let flag): sqlite3_bind_int(insert, place, flag ? 1 : 0)
                case .number(let number):
                    if number == number.rounded(), abs(number) < 1e15 { sqlite3_bind_int64(insert, place, Int64(number)) } else { sqlite3_bind_double(insert, place, number) }
                case .text(let text): sqlite3_bind_text(insert, place, text, -1, keepsCopy)
                }
            }
            sqlite3_step(insert)
            sqlite3_reset(insert)
        }
        sqlite3_exec(db, "COMMIT", nil, nil, nil)
    }

    private static func value(_ statement: OpaquePointer, _ column: Int32) -> RunValue {
        switch sqlite3_column_type(statement, column) {
        case SQLITE_INTEGER: .number(Double(sqlite3_column_int64(statement, column)))
        case SQLITE_FLOAT: .number(sqlite3_column_double(statement, column))
        case SQLITE_TEXT: .text(String(String(cString: sqlite3_column_text(statement, column)).prefix(2000)))
        default: .null
        }
    }
}
