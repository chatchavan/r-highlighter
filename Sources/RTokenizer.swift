import Foundation

/// The kinds of R code that can be styled separately. Names match the keys in style.json.
enum TokenKind: String, CaseIterable {
    case plain, comment, string, number, constant, keyword, function, argument, `operator`
}

struct Token: Equatable {
    var kind: TokenKind
    var text: String
}

/// Splits R code into styled pieces. Joining the pieces always gives back the normalized input.
enum RTokenizer {
    static let keywords: Set<String> = ["if", "else", "repeat", "while", "function", "for", "in", "next", "break"]
    static let constants: Set<String> = [
        "TRUE", "FALSE", "NULL", "NA", "NA_integer_", "NA_real_", "NA_complex_", "NA_character_", "Inf", "NaN", "T", "F",
    ]
    private static let operators = ["<<-", "->>", "|>", "<-", "->", "<=", ">=", "==", "!=", "&&", "||", ":::", "::", ":="]
    private static let closingQuote: [Character: Set<Character>] = [
        "\"": ["\""], "'": ["'"],
        // Keynote may turn straight quotes into curly ones, sometimes only at one end.
        "“": ["”", "\""], "‘": ["’", "'"],
    ]
    private static let rawClosing: [Character: Character] = ["(": ")", "[": "]", "{": "}"]

    /// Uses "\n" line ends, and ordinary spaces instead of the non-breaking ones found in copied HTML.
    static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    /// True when text has some sign of being code, so that single words and prose stay plain.
    static func looksLikeR(_ text: String) -> Bool {
        let signs = [
            #"<-|\|>|%[^%\s]*%|:::?[A-Za-z.]"#,                 // assignment, pipes, pkg::name
            #"[A-Za-z0-9._]\((?!s\))"#,                          // a call, but not "slide(s)"
            #"[A-Za-z0-9._\])]\s*(==|!=|<=|>=|=)\s*\S"#,         // assignment with =, comparisons
            #"[A-Za-z0-9._)]\$[A-Za-z.`]"#,                      // df$column
            #"[A-Za-z0-9._]\[[^\]]*\]"#,                         // x[1]
            #"(?m)^\s*#"#,                                       // a comment line
            #"(?m)^\s*[A-Za-z.][A-Za-z0-9._]*\s*~\s*\S"#,        // a formula
        ]
        return signs.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    static func tokenize(_ input: String) -> [Token] {
        let s = Array(normalize(input))
        var tokens: [Token] = []
        var brackets: [Character] = []
        var i = 0

        func emit(_ kind: TokenKind, to end: Int) {
            let text = String(s[i..<end])
            if let last = tokens.last, last.kind == kind {
                tokens[tokens.count - 1].text += text
            } else {
                tokens.append(Token(kind: kind, text: text))
            }
            i = end
        }
        func at(_ k: Int) -> Character? { k >= 0 && k < s.count ? s[k] : nil }
        func isDigit(_ c: Character?) -> Bool { c.map { ("0"..."9").contains($0) } ?? false }
        func isNameStart(_ c: Character) -> Bool { c.isLetter || c == "." || c == "_" }
        func isNamePart(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "." || c == "_" }
        func lineEnd(from k: Int) -> Int { s[k...].firstIndex(of: "\n") ?? s.count }

        while i < s.count {
            let c = s[i]

            if c.isWhitespace {
                var j = i
                while let d = at(j), d.isWhitespace { j += 1 }
                emit(.plain, to: j)
            } else if c == "#" {
                emit(.comment, to: lineEnd(from: i))
            } else if c == "`", at(i + 1) == "`", at(i + 2) == "`" {
                // The ```{r} lines around a chunk in R Markdown and Quarto.
                emit(.comment, to: lineEnd(from: i))
            } else if c == "r" || c == "R", let end = rawStringEnd(s, from: i) {
                emit(.string, to: end)
            } else if let closing = closingQuote[c] {
                var j = i + 1
                while let d = at(j), !closing.contains(d) { j += d == "\\" ? 2 : 1 }
                emit(.string, to: min(j + 1, s.count))
            } else if c == "`" {
                var j = i + 1
                while let d = at(j), d != "`", d != "\n" { j += 1 }
                let end = at(j) == "`" ? j + 1 : j
                emit(nameKind(s, end: end, inCall: brackets.last == "("), to: end)
            } else if isDigit(c) || (c == "." && isDigit(at(i + 1))) {
                emit(.number, to: numberEnd(s, from: i))
            } else if isNameStart(c) {
                var j = i
                while let d = at(j), isNamePart(d) { j += 1 }
                let name = String(s[i..<j])
                if keywords.contains(name) {
                    emit(.keyword, to: j)
                } else if constants.contains(name) {
                    emit(.constant, to: j)
                } else {
                    emit(nameKind(s, end: j, inCall: brackets.last == "("), to: j)
                }
            } else if c == "\\", at(i + 1) == "(" {
                emit(.keyword, to: i + 1)  // the short form of function(x)
            } else if c == "%", let close = s[(i + 1)...].firstIndex(where: { $0 == "%" || $0 == "\n" }), s[close] == "%" {
                emit(.operator, to: close + 1)
            } else if let op = operators.first(where: { s[i...].starts(with: $0) }) {
                emit(.operator, to: i + op.count)
            } else if "+-*/^=<>!&|~?:$@".contains(c) {
                emit(.operator, to: i + 1)
            } else {
                if "([{".contains(c) { brackets.append(c) }
                if ")]}".contains(c) { _ = brackets.popLast() }
                emit(.plain, to: i + 1)
            }
        }
        return tokens
    }

    /// A name before "(" is a function. Inside a call, a name before a single "=" is an argument.
    private static func nameKind(_ s: [Character], end: Int, inCall: Bool) -> TokenKind {
        var j = end
        while j < s.count, s[j] == " " || s[j] == "\t" { j += 1 }
        guard j < s.count else { return .plain }
        if s[j] == "(" { return .function }
        if inCall, s[j] == "=", j + 1 >= s.count || s[j + 1] != "=" { return .argument }
        return .plain
    }

    private static func numberEnd(_ s: [Character], from start: Int) -> Int {
        func matches(_ k: Int, _ set: String) -> Bool { k < s.count && set.contains(s[k]) }
        var j = start
        if s[j] == "0", matches(j + 1, "xX") {
            j += 2
            while matches(j, "0123456789abcdefABCDEF") { j += 1 }
        } else {
            while matches(j, "0123456789.") { j += 1 }
            if matches(j, "eE") {
                let k = matches(j + 1, "+-") ? j + 2 : j + 1
                if matches(k, "0123456789") {
                    j = k
                    while matches(j, "0123456789") { j += 1 }
                }
            }
        }
        return matches(j, "Li") ? j + 1 : j
    }

    /// The end of a raw string such as r"(C:\path)" or R"--[text]--", or nil if this isn't one.
    private static func rawStringEnd(_ s: [Character], from start: Int) -> Int? {
        var j = start + 1
        guard j < s.count, s[j] == "\"" || s[j] == "'" else { return nil }
        let quote = s[j]
        j += 1
        var dashes = 0
        while j < s.count, s[j] == "-" { dashes += 1; j += 1 }
        guard j < s.count, let close = rawClosing[s[j]] else { return nil }
        let ending = [close] + Array(repeating: "-", count: dashes) + [quote]
        j += 1
        while j < s.count {
            if s[j...].starts(with: ending) { return j + ending.count }
            j += 1
        }
        return s.count
    }
}
