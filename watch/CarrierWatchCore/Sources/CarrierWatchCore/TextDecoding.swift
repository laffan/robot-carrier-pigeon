import Foundation

enum Regex {
    static func make(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    static func replace(_ s: String, _ re: NSRegularExpression, with template: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }
}

/// Bytes in a MIME charset to a Swift string.
public enum Charset {
    public static func string(from data: Data, charset: String?) -> String {
        let name = (charset ?? "utf-8").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        let encoding: String.Encoding
        switch name {
        case "iso-8859-1", "iso8859-1", "latin1", "l1": encoding = .isoLatin1
        case "windows-1252", "cp1252": encoding = .windowsCP1252
        case "us-ascii", "ascii": encoding = .ascii
        case "utf-16": encoding = .utf16
        case "iso-8859-2": encoding = .isoLatin2
        case "shift_jis", "shift-jis": encoding = .shiftJIS
        case "iso-2022-jp": encoding = .iso2022JP
        case "euc-jp": encoding = .japaneseEUC
        default: encoding = .utf8
        }
        if let s = String(data: data, encoding: encoding) { return s }
        if let s = String(data: data, encoding: .utf8) { return s }
        return String(decoding: data, as: UTF8.self)
    }

    /// The charset parameter of a Content-Type header.
    public static func parameter(in contentType: String) -> String? {
        let re = Regex.make("(?i)charset\\s*=\\s*\"?([^\";\\s]+)")
        let ns = contentType as NSString
        guard let m = re.firstMatch(in: contentType, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}

/// RFC 2047 encoded words in headers, e.g. `=?UTF-8?B?w6l0w6k=?=`.
public enum RFC2047 {
    private static let word = Regex.make("=\\?([^?\\s]+)\\?([bBqQ])\\?([^?\\s]*)\\?=")

    public static func decode(_ s: String) -> String {
        guard s.contains("=?") else { return s }
        let ns = s as NSString
        var out = ""
        var last = 0
        // Adjacent words in the same charset are joined before decoding, so a
        // character split across two words survives.
        var pending = Data()
        var pendingCharset: String?

        func flush() {
            if !pending.isEmpty || pendingCharset != nil {
                out += Charset.string(from: pending, charset: pendingCharset)
            }
            pending = Data()
            pendingCharset = nil
        }

        for m in word.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            let gap = ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let charset = ns.substring(with: m.range(at: 1)).split(separator: "*").first.map(String.init)?.lowercased()
            let kind = ns.substring(with: m.range(at: 2)).uppercased()
            let text = ns.substring(with: m.range(at: 3))
            let decoded = kind == "B" ? Data(base64Encoded: padded(text)) : qDecode(text)
            let onlySpace = gap.allSatisfy { $0 == " " || $0 == "\t" || $0 == "\r" || $0 == "\n" }
            guard let bytes = decoded else {
                flush()
                out += gap + ns.substring(with: m.range)
                last = m.range.location + m.range.length
                continue
            }
            if pendingCharset != nil && onlySpace && charset == pendingCharset {
                pending.append(bytes)
            } else {
                let joinsPrevious = pendingCharset != nil && onlySpace
                flush()
                if !joinsPrevious { out += gap }
                pending = bytes
                pendingCharset = charset
            }
            last = m.range.location + m.range.length
        }
        flush()
        out += ns.substring(from: last)
        return out
    }

    private static func padded(_ s: String) -> String {
        s + String(repeating: "=", count: (4 - s.count % 4) % 4)
    }

    private static func qDecode(_ s: String) -> Data? {
        var out = Data()
        var bytes = Array(s.utf8)[...]
        while let b = bytes.popFirst() {
            if b == UInt8(ascii: "_") {
                out.append(0x20)
            } else if b == UInt8(ascii: "="), bytes.count >= 2,
                      let v = UInt8(String(decoding: bytes.prefix(2), as: UTF8.self), radix: 16) {
                out.append(v)
                bytes = bytes.dropFirst(2)
            } else {
                out.append(b)
            }
        }
        return out
    }
}

/// Parses From/To/Cc/Reply-To values.
public enum AddressParser {
    public static func parse(_ value: String) -> Address? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return nil }
        if let lt = v.lastIndex(of: "<"), let gt = v[lt...].firstIndex(of: ">") {
            let email = v[v.index(after: lt)..<gt].trimmingCharacters(in: .whitespaces)
            var name = v[..<lt].trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("\""), name.hasSuffix("\""), name.count >= 2 {
                name = String(name.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"")
            }
            guard !email.isEmpty else { return nil }
            return Address(name: name, email: email)
        }
        guard v.contains("@") else { return nil }
        return Address(email: v)
    }

    /// Splits on commas outside quotes and angle brackets.
    public static func parseList(_ value: String) -> [Address] {
        var parts: [String] = []
        var current = ""
        var inQuotes = false
        var inAngle = false
        var escaped = false
        for ch in value {
            if escaped { current.append(ch); escaped = false; continue }
            switch ch {
            case "\\" where inQuotes: escaped = true; current.append(ch)
            case "\"": inQuotes.toggle(); current.append(ch)
            case "<" where !inQuotes: inAngle = true; current.append(ch)
            case ">" where !inQuotes: inAngle = false; current.append(ch)
            case "," where !inQuotes && !inAngle: parts.append(current); current = ""
            default: current.append(ch)
            }
        }
        parts.append(current)
        return parts.compactMap(parse)
    }
}

/// HTML mail and Gmail snippets to readable plain text.
public enum HTMLText {
    private static let hidden = Regex.make("(?is)<(head|style|script|title)\\b[^>]*>.*?</\\1\\s*>")
    private static let comments = Regex.make("(?s)<!--.*?-->")
    private static let breaks = Regex.make("(?i)<br\\s*/?>")
    private static let blockEnds = Regex.make("(?i)</(p|div|tr|h[1-6]|li|blockquote|table|ul|ol)\\s*>")
    private static let listItems = Regex.make("(?i)<li\\b[^>]*>")
    private static let tags = Regex.make("<[^>]+>")
    private static let entities = Regex.make("&(#[xX][0-9a-fA-F]+|#[0-9]+|[a-zA-Z][a-zA-Z0-9]*);")
    private static let manyBlankLines = Regex.make("\\n{3,}")

    public static func plain(_ html: String) -> String {
        var s = html.replacingOccurrences(of: "\r\n", with: "\n")
        s = Regex.replace(s, hidden, with: "")
        s = Regex.replace(s, comments, with: "")
        s = s.replacingOccurrences(of: "\n", with: " ")
        s = Regex.replace(s, breaks, with: "\n")
        s = Regex.replace(s, blockEnds, with: "\n")
        s = Regex.replace(s, listItems, with: "• ")
        s = Regex.replace(s, tags, with: "")
        s = decodeEntities(s)
        return tidy(s)
    }

    /// Trims each line, drops invisible characters and collapses runs of blank lines.
    public static func tidy(_ text: String) -> String {
        let invisible: Set<Character> = ["\u{200B}", "\u{200C}", "\u{200D}", "\u{FEFF}", "\u{034F}", "\u{00AD}"]
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                let kept = line.filter { !invisible.contains($0) }
                    .replacingOccurrences(of: "\u{00A0}", with: " ")
                return kept.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
            }
        let joined = lines.joined(separator: "\n")
        return Regex.replace(joined, manyBlankLines, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "mdash": "—", "ndash": "–", "hellip": "…", "rsquo": "’", "lsquo": "‘",
        "rdquo": "”", "ldquo": "“", "copy": "©", "reg": "®", "trade": "™",
        "bull": "•", "middot": "·", "zwnj": "", "zwj": "", "shy": "", "euro": "€",
        "pound": "£", "laquo": "«", "raquo": "»", "times": "×", "deg": "°",
    ]

    public static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        let ns = s as NSString
        var out = ""
        var last = 0
        for m in entities.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let name = ns.substring(with: m.range(at: 1))
            var replacement: String?
            if name.hasPrefix("#x") || name.hasPrefix("#X") {
                replacement = UInt32(name.dropFirst(2), radix: 16).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
            } else if name.hasPrefix("#") {
                replacement = UInt32(name.dropFirst(), radix: 10).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
            } else {
                replacement = named[name.lowercased()]
            }
            out += replacement ?? ns.substring(with: m.range)
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }
}

/// Hides quoted history, as Carrier collapses it behind •••.
public enum QuotedText {
    private static let attribution = Regex.make("(?i)^\\s*(on\\s.+\\swrote:|le\\s.+\\sa écrit\\s?:|am\\s.+\\sschrieb\\s.+:|el\\s.+\\sescribió:)\\s*$")

    /// The new part of a message: text above the first attribution line
    /// ("On … wrote:"), an Outlook separator, or a trailing block of `>` lines.
    public static func stripped(_ text: String) -> String {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var cut = lines.count
        for i in lines.indices {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if matches(attribution, line) { cut = i; break }
            // Attributions that wrap: "On Mon, 1 Jan … <a@b.c>" + "wrote:".
            if i + 1 < lines.count, trimmed.lowercased().hasPrefix("on "),
               lines[i + 1].trimmingCharacters(in: .whitespaces).lowercased() == "wrote:" { cut = i; break }
            if trimmed.hasPrefix("-----Original Message-----") || trimmed.hasPrefix("________________________________") {
                cut = i; break
            }
        }
        var kept = Array(lines[..<cut])
        // A trailing quoted block (bottom-posted history).
        while let last = kept.last, last.trimmingCharacters(in: .whitespaces).hasPrefix(">") || last.trimmingCharacters(in: .whitespaces).isEmpty {
            kept.removeLast()
        }
        let result = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : result
    }

    private static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
}
