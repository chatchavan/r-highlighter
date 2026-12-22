import AppKit

/// Run with: "R Highlighter.app/Contents/MacOS/RHighlighter" --test
/// It uses a private clipboard, so it never touches what you have copied.
enum SelfTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ passed: Bool) {
            print(passed ? "ok    \(name)" : "FAIL  \(name)")
            if !passed { failures += 1 }
        }
        func has(_ code: String, _ kind: TokenKind, _ text: String) -> Bool {
            RTokenizer.tokenize(code).contains(Token(kind: kind, text: text))
        }

        check("function call", has("mean(x)", .function, "mean"))
        check("package function", has("dplyr::filter(d)", .function, "filter"))
        check("argument", has("c(game1 = 12)", .argument, "game1"))
        check("assignment is not an argument", !has("x = 1", .argument, "x"))
        check("comparison is not an argument", !has("filter(x == 1)", .argument, "x"))
        check("assignment in braces in a call", !has("f({ y = 1 })", .argument, "y"))
        check("keywords", has("for (i in x) y", .keyword, "for") && has("for (i in x) y", .keyword, "in"))
        check("function keyword", has("function(x) x", .keyword, "function"))
        check("lambda", has("map(x, \\(i) i)", .keyword, "\\"))
        check("constants", has("f(TRUE, NULL)", .constant, "TRUE") && has("f(TRUE, NULL)", .constant, "NULL"))
        for number in ["1e-5", "10L", "0x1F", ".5", "2i", "3.14"] {
            check("number \(number)", RTokenizer.tokenize(number) == [Token(kind: .number, text: number)])
        }
        check("name with a digit", RTokenizer.tokenize("df_2.x") == [Token(kind: .plain, text: "df_2.x")])
        for op in ["<-", "|>", "%>%", "%in%", "<<-", "=="] { check("operator \(op)", has("a \(op) b", .operator, op)) }
        check("escaped quote", has(#"f("a\"b") # c"#, .string, #""a\"b""#))
        check("hash in a string", has(##"f("#fff")"##, .string, ##""#fff""##))
        check("quote in a comment", has("# don't\nx", .comment, "# don't"))
        check("raw string", has(#"r"(C:\a "b")" + 1"#, .string, #"r"(C:\a "b")""#))
        check("raw string with dashes", has(#"r"--[a]-]--" + 1"#, .string, #"r"--[a]-]--""#))
        check("curly quotes", has("f(“tukey\")", .string, "“tukey\""))
        check("chunk header", has("```{r}\nx\n```", .comment, "```{r}"))
        check("unfinished string", RTokenizer.tokenize("\"abc").first?.kind == .string)
        check("string ending in a backslash", RTokenizer.tokenize("\"abc\\").first?.kind == .string)

        let messy = "a\u{00A0}<-\u{00A0}1\r\nb %oops\n`x y` $ [ ) } 'é' 👩‍🏫 # ü"
        check("nothing lost", RTokenizer.tokenize(messy).map(\.text).joined() == RTokenizer.normalize(messy))
        check("spaces cleaned", !RTokenizer.normalize(messy).contains("\u{00A0}"))
        check("empty input", RTokenizer.tokenize("").isEmpty)

        for code in ["x <- 1", "mean(x)", "df$time", "a |>\n  b()", "x[1]", "# note", "wpm ~ cond", "n = 15"] {
            check("is code: \(code.debugDescription)", RTokenizer.looksLikeR(code))
        }
        for prose in ["mtcars", "The results were clear.", "See the slide(s) below", "~/Desktop/data.csv", "9:45 - Done"] {
            check("is not code: \(prose)", !RTokenizer.looksLikeR(prose))
        }

        do {
            guard let url = AppDelegate.bundledStyleURL else { throw CodeStyle.Problem("style.json is missing from the app") }
            let style = try CodeStyle.load(from: url)
            check("default sizes stop at 24", style.size == 24 && style.sizes?.max() == 24)

            let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
            defer { try? FileManager.default.removeItem(at: file) }
            var edited = style
            edited.size = 17.5
            edited.colors["string"] = "123ABC"
            edited.bold = ["keyword"]
            try edited.save(to: file)
            check("saved style reads back the same", try CodeStyle.load(from: file) == edited)
            try style.save(to: file)
            check("saved style reads back the same, defaults", try CodeStyle.load(from: file) == style)

            var old = edited
            old.sizes = nil
            old.size = 30
            let updated = old.updated(from: style)
            check("old settings get the new sizes", updated.size == 24 && updated.sizes == style.sizes)
            check("old settings keep their colors", updated.colors == old.colors && updated.bold == old.bold)
            edited.size = 30
            check("a larger size set by hand is kept", edited.updated(from: style) == edited)
            check("color to hex and back", CodeStyle.color("2A5FE0").flatMap(CodeStyle.hex) == "2A5FE0")
            check("contrast", abs(CodeStyle.contrast(.black, .white) - 21) < 0.01)
            for (name, hex) in style.colors {
                let contrast = CodeStyle.contrast(CodeStyle.color(hex) ?? .white, StyleWindow.slideBackground)
                check("contrast of \(name)", contrast >= 4.5)
            }

            try style.save(to: file)
            let editor = try StyleEditor(url: file)
            var byHand = style
            byHand.sizes = [12, 24]
            try byHand.save(to: file)
            editor.change { $0.colors["string"] = "123ABC" }
            editor.saveNow()
            let merged = try CodeStyle.load(from: file)
            check("saving a color keeps sizes edited by hand", merged.sizes == [12, 24] && merged.colors["string"] == "123ABC")
            try "{ \"size\": 24, oops".write(to: file, atomically: true, encoding: .utf8)
            editor.change { $0.colors["string"] = "2B7A2B" }
            editor.saveNow()
            check("a file with a mistake is not overwritten",
                  try String(contentsOf: file, encoding: .utf8) == "{ \"size\": 24, oops" && editor.problem != nil)

            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }

            board.clearContents()
            board.setString("x <- mean(y) # é", forType: .string)
            check("clipboard is styled", Clipboard.style(board, with: style, onlyIfCode: true) == .styled)
            check("plain text is kept", board.string(forType: .string) == "x <- mean(y) # é")
            let rtf = board.data(forType: .rtf).flatMap { NSAttributedString(rtf: $0, documentAttributes: nil) }
            check("RTF has the same text", rtf?.string == "x <- mean(y) # é")
            let font = rtf?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
            check("RTF has the font and size", font?.fontName == style.font && font?.pointSize == CGFloat(style.size))
            let color = (rtf?.attribute(.foregroundColor, at: 5, effectiveRange: nil) as? NSColor)?.usingColorSpace(.sRGB)
            let wanted = CodeStyle.color(style.colors["function"] ?? "")
            check("RTF has the function color", color != nil && wanted != nil
                && abs(color!.redComponent - wanted!.redComponent) < 0.01
                && abs(color!.greenComponent - wanted!.greenComponent) < 0.01
                && abs(color!.blueComponent - wanted!.blueComponent) < 0.01)
            check("own output is skipped", Clipboard.style(board, with: style, onlyIfCode: true) == .nothingToDo)

            Clipboard.makePlain(board)
            check("plain again", board.data(forType: .rtf) == nil && board.string(forType: .string) != nil)

            board.clearContents()
            board.setString("mtcars", forType: .string)
            check("a single word stays plain", Clipboard.style(board, with: style, onlyIfCode: true) == .notCode)

            board.clearContents()
            board.setString("secret(1)", forType: .string)
            board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
            check("passwords are left alone", Clipboard.style(board, with: style, onlyIfCode: true) == .nothingToDo)
        } catch {
            check("style.json loads: \(error.localizedDescription)", false)
        }

        print(failures == 0 ? "All checks passed" : "\(failures) checks failed")
        return failures == 0
    }
}
