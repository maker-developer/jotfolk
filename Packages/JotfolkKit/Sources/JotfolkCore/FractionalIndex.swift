/// Fractional indexing: ordering keys that let us insert an item between any two others
/// without renumbering its siblings.
///
/// Keys are strings over a base-62 alphabet whose characters sort in ASCII order
/// (`0-9 < A-Z < a-z`), so plain `String` comparison gives the order. This matters for sync:
/// moving one block or page rewrites only that record's key, so two devices editing
/// different items never conflict.
///
/// Based on the well-known "midpoint" algorithm (as in the `fractional-indexing` library),
/// without the integer prefix. Keys never end in the zero digit.
public enum FractionalIndex {
    /// The base-62 alphabet, in ascending ASCII order.
    static let digits: [UInt8] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz".utf8)
    static let zero: UInt8 = digits[0]

    public enum KeyError: Error, Equatable {
        case invalidOrder
        case trailingZero
        case invalidCharacter
    }

    /// Returns a key that sorts strictly between `lower` and `upper`.
    ///
    /// - Parameters:
    ///   - lower: The key before the new position, or `nil` for "before everything".
    ///   - upper: The key after the new position, or `nil` for "after everything".
    public static func key(between lower: String?, and upper: String?) throws -> String {
        let a = Array((lower ?? "").utf8)
        let b = upper.map { Array($0.utf8) }
        try validate(a)
        if let b {
            try validate(b)
            guard a.lexicographicallyPrecedes(b) else { throw KeyError.invalidOrder }
        }
        return String(decoding: midpoint(a, b), as: UTF8.self)
    }

    /// Returns `count` ascending keys that all sort between `lower` and `upper`.
    public static func keys(count: Int, between lower: String? = nil, and upper: String? = nil) throws -> [String] {
        guard count > 0 else { return [] }
        var result: [String] = []
        result.reserveCapacity(count)
        var previous = lower
        for _ in 0..<count {
            let next = try key(between: previous, and: upper)
            result.append(next)
            previous = next
        }
        return result
    }

    /// A key that sorts after `key` (or the first key if `key` is `nil`). Never throws for valid keys.
    public static func key(after key: String?) -> String {
        (try? Self.key(between: key, and: nil)) ?? "V"
    }

    /// A key that sorts before `key` (or the first key if `key` is `nil`). Never throws for valid keys.
    public static func key(before key: String?) -> String {
        (try? Self.key(between: nil, and: key)) ?? "V"
    }

    // MARK: - Internals

    private static func validate(_ key: [UInt8]) throws {
        if key.last == zero { throw KeyError.trailingZero }
        for byte in key where digitValue(byte) == nil { throw KeyError.invalidCharacter }
    }

    private static func digitValue(_ byte: UInt8) -> Int? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): Int(byte - UInt8(ascii: "0"))
        case UInt8(ascii: "A")...UInt8(ascii: "Z"): Int(byte - UInt8(ascii: "A")) + 10
        case UInt8(ascii: "a")...UInt8(ascii: "z"): Int(byte - UInt8(ascii: "a")) + 36
        default: nil
        }
    }

    /// `a` may be empty; `b == nil` means "no upper bound". Requires `a < b`.
    private static func midpoint(_ a: [UInt8], _ b: [UInt8]?) -> [UInt8] {
        if let b {
            // Skip the common prefix (treating a missing digit in `a` as zero).
            var n = 0
            while n < b.count && (n < a.count ? a[n] : zero) == b[n] {
                n += 1
            }
            if n > 0 {
                let restA = n < a.count ? Array(a[n...]) : []
                return Array(b[..<n]) + midpoint(restA, Array(b[n...]))
            }
        }
        // The first digits differ (or there is no upper bound).
        let digitA = a.first.flatMap(digitValue) ?? 0
        let digitB = b.flatMap { $0.first.flatMap(digitValue) } ?? digits.count
        if digitB - digitA > 1 {
            let mid = Int((Double(digitA + digitB) * 0.5).rounded())
            return [digits[mid]]
        }
        // The first digits are consecutive.
        if let b, b.count > 1 {
            return [b[0]]
        }
        let restA = a.isEmpty ? [] : Array(a.dropFirst())
        return [digits[digitA]] + midpoint(restA, nil)
    }
}
