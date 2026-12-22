import AppKit

/// The font and colors, read from style.json.
struct CodeStyle: Decodable, Equatable {
    var font: String
    var size: Double
    /// The sizes offered in the menu.
    var sizes: [Double]?
    var colors: [String: String]
    var italic: [String]?
    var bold: [String]?

    struct Problem: LocalizedError {
        var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    static func load(from url: URL) throws -> CodeStyle {
        let style = try JSONDecoder().decode(CodeStyle.self, from: Data(contentsOf: url))
        guard style.size > 0, (style.sizes ?? []).allSatisfy({ $0 > 0 }) else {
            throw Problem("Every size must be more than 0.")
        }
        guard NSFont(name: style.font, size: style.size) != nil else {
            throw Problem("The font \(style.font) isn't installed. Use its PostScript name, such as Menlo-Regular.")
        }
        for (name, hex) in style.colors {
            guard TokenKind(rawValue: name) != nil else { throw Problem("\"\(name)\" isn't a kind of code this app knows.") }
            guard color(hex) != nil else { throw Problem("\"\(hex)\" for \(name) isn't a color like 2A5FE0.") }
        }
        for name in (style.italic ?? []) + (style.bold ?? []) where TokenKind(rawValue: name) == nil {
            throw Problem("\"\(name)\" isn't a kind of code this app knows.")
        }
        return style
    }

    /// Writes style.json in a fixed layout that is easy to edit by hand.
    func save(to url: URL) throws {
        func quoted(_ text: String) throws -> String {
            String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
        }
        func list(_ names: [String]?) throws -> String { try (names ?? []).map(quoted).joined(separator: ", ") }
        let colorLines = try TokenKind.allCases.compactMap { kind in
            try colors[kind.rawValue].map { "    \(try quoted(kind.rawValue)): \(try quoted($0))" }
        }
        var lines = ["{", "  \"font\": \(try quoted(font)),", "  \"size\": \(Self.number(size)),"]
        if let sizes { lines.append("  \"sizes\": [\(sizes.map(Self.number).joined(separator: ", "))],") }
        lines += ["  \"colors\": {", colorLines.joined(separator: ",\n"), "  },"]
        lines += ["  \"italic\": [\(try list(italic))],", "  \"bold\": [\(try list(bold))]", "}", ""]
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// 24 rather than 24.0
    static func number(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(value)
    }

    /// Version 0.1 had no list of sizes and used 30 pt. This adds the list and applies the 24 pt limit once.
    func updated(from defaults: CodeStyle) -> CodeStyle {
        guard sizes == nil, let newSizes = defaults.sizes, let largest = newSizes.max() else { return self }
        var style = self
        style.sizes = newSizes
        style.size = min(size, largest)
        return style
    }

    static func hex(_ color: NSColor) -> String? {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        let parts = [c.redComponent, c.greenComponent, c.blueComponent].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "%02X%02X%02X", parts[0], parts[1], parts[2])
    }

    /// The contrast ratio between two colors, from 1 to 21, as defined by WCAG.
    static func contrast(_ a: NSColor, _ b: NSColor) -> Double {
        func luminance(_ color: NSColor) -> Double {
            guard let c = color.usingColorSpace(.sRGB) else { return 0 }
            let parts = [c.redComponent, c.greenComponent, c.blueComponent].map { value -> Double in
                let v = Double(value)
                return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
        }
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    static func color(_ hex: String) -> NSColor? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let v = UInt32(digits, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255,
                       blue: CGFloat(v & 255) / 255, alpha: 1)
    }

    func attributes(for kind: TokenKind) -> [NSAttributedString.Key: Any] {
        var font = NSFont(name: self.font, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        if italic?.contains(kind.rawValue) == true {
            font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        }
        if bold?.contains(kind.rawValue) == true {
            font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        }
        let hex = colors[kind.rawValue] ?? colors["plain"] ?? "000000"
        return [.font: font, .foregroundColor: Self.color(hex) ?? .black]
    }

    func highlight(_ code: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for token in RTokenizer.tokenize(code) {
            result.append(NSAttributedString(string: token.text, attributes: attributes(for: token.kind)))
        }
        return result
    }

    func rtf(_ code: String) -> Data? {
        let text = highlight(code)
        return text.rtf(from: NSRange(location: 0, length: text.length),
                        documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }
}
