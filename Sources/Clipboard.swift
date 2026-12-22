import AppKit

enum Clipboard {
    /// Put on everything this app writes, so that it never processes its own output.
    static let marker = NSPasteboard.PasteboardType("local.r-highlighter.styled")
    /// Password managers and similar apps use these to ask clipboard tools to stay away.
    private static let offLimits = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
        .map(NSPasteboard.PasteboardType.init(_:))

    enum Outcome { case styled, notCode, nothingToDo }

    /// Adds a styled version next to the plain text. Pasting into RStudio still gives plain code.
    static func style(_ board: NSPasteboard, with style: CodeStyle, onlyIfCode: Bool) -> Outcome {
        let types = board.types ?? []
        guard !types.contains(marker), !types.contains(where: offLimits.contains) else { return .nothingToDo }
        let count = board.changeCount
        guard let text = board.string(forType: .string), !text.isEmpty else { return .nothingToDo }
        if onlyIfCode, !RTokenizer.looksLikeR(text) { return .notCode }
        guard let rtf = style.rtf(text) else { return .nothingToDo }
        // Something newer may have been copied while the text was being styled.
        guard board.changeCount == count else { return .nothingToDo }
        write(RTokenizer.normalize(text), rtf: rtf, to: board)
        return .styled
    }

    static func makePlain(_ board: NSPasteboard) {
        guard let text = board.string(forType: .string) else { return }
        write(text, rtf: nil, to: board)
    }

    private static func write(_ text: String, rtf: Data?, to board: NSPasteboard) {
        board.clearContents()
        let item = NSPasteboardItem()
        if let rtf { item.setData(rtf, forType: .rtf) }
        item.setString(text, forType: .string)
        item.setString("1", forType: marker)
        board.writeObjects([item])
    }
}
