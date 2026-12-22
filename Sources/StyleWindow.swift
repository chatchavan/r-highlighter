import AppKit
import SwiftUI

/// The style being edited. Changes are saved to style.json shortly after they are made.
final class StyleEditor: ObservableObject {
    @Published private(set) var style: CodeStyle
    @Published private(set) var problem: String?
    let opened: CodeStyle
    private let url: URL
    private var pendingSave: DispatchWorkItem?

    init(url: URL) throws {
        self.url = url
        opened = try CodeStyle.load(from: url)
        style = opened
    }

    func change(_ edit: (inout CodeStyle) -> Void) {
        var changed = style
        edit(&changed)
        guard changed != style else { return }
        style = changed
        // Dragging in the color picker makes many small changes, so wait for a short pause.
        pendingSave?.cancel()
        let save = DispatchWorkItem { [weak self] in self?.saveNow() }
        pendingSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: save)
    }

    func saveNow() {
        guard let pending = pendingSave else { return }
        pending.cancel()
        pendingSave = nil
        do {
            // Only the look belongs to this window. Reading the file again keeps a font or sizes edited by hand
            // meanwhile, and leaves a file with a mistake in it alone instead of overwriting it.
            var saved = try CodeStyle.load(from: url)
            saved.colors = style.colors
            saved.italic = style.italic
            saved.bold = style.bold
            try saved.save(to: url)
            style = saved
            problem = nil
        } catch {
            problem = "Couldn't save: \(error.localizedDescription)"
        }
    }

    /// Picks up changes made to the file elsewhere, unless there are newer ones here.
    func reload() {
        guard pendingSave == nil else { return }
        do {
            let loaded = try CodeStyle.load(from: url)
            if loaded != style { style = loaded }
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    func color(_ kind: TokenKind) -> NSColor {
        CodeStyle.color(style.colors[kind.rawValue] ?? style.colors["plain"] ?? "000000") ?? .black
    }

    func colorBinding(_ kind: TokenKind) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: self.color(kind)) },
            set: { new in
                guard let hex = CodeStyle.hex(NSColor(new)) else { return }
                self.change { $0.colors[kind.rawValue] = hex }
            })
    }

    func traitBinding(_ list: WritableKeyPath<CodeStyle, [String]?>, _ kind: TokenKind) -> Binding<Bool> {
        Binding(
            get: { self.style[keyPath: list]?.contains(kind.rawValue) == true },
            set: { on in
                self.change { style in
                    var names = (style[keyPath: list] ?? []).filter { $0 != kind.rawValue }
                    if on { names.append(kind.rawValue) }
                    style[keyPath: list] = names
                }
            })
    }

    /// Colors, bold and italic from another style. The font and sizes stay as they are.
    func useLook(of other: CodeStyle) {
        change {
            $0.colors = other.colors
            $0.italic = other.italic
            $0.bold = other.bold
        }
    }
}

struct StyleView: View {
    @ObservedObject var editor: StyleEditor
    let defaults: CodeStyle?

    static let sample = """
        # Compare typing speed by device
        library(tidyverse)

        speed <- typing |>
          filter(wpm > 0, !is.na(device)) |>
          group_by(device) |>
          summarize(mean = mean(wpm), n = n())

        m <- lm(wpm ~ device, data = typing)
        if (nrow(speed) == 2) print("two devices")
        square <- function(x) x^2
        long <- TRUE
        """

    private static let names: [(TokenKind, String)] = [
        (.plain, "Plain text"), (.comment, "Comments"), (.string, "Strings"), (.number, "Numbers"),
        (.constant, "Constants (TRUE, NULL)"), (.keyword, "Keywords (if, function)"),
        (.function, "Function calls"), (.argument, "Argument names"), (.operator, "Operators (<-, |>)"),
    ]

    var body: some View {
        HStack(spacing: 0) {
            controls
                .padding(16)
                .frame(width: 370)
                .frame(maxHeight: .infinity, alignment: .top)
            Divider()
            CodePreview(text: editor.style.highlight(Self.sample))
        }
        .frame(minWidth: 860, minHeight: 440)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                ForEach(Self.names, id: \.0) { kind, name in
                    GridRow {
                        ColorPicker(name, selection: editor.colorBinding(kind), supportsOpacity: false)
                            .labelsHidden()
                        VStack(alignment: .leading, spacing: 0) {
                            Text(name)
                            if CodeStyle.contrast(editor.color(kind), StyleWindow.slideBackground) < 4.5 {
                                Text("Hard to read on the slide background")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Toggle(isOn: editor.traitBinding(\.bold, kind)) { Image(systemName: "bold") }
                            .toggleStyle(.button)
                            .accessibilityLabel("\(name): bold")
                        Toggle(isOn: editor.traitBinding(\.italic, kind)) { Image(systemName: "italic") }
                            .toggleStyle(.button)
                            .accessibilityLabel("\(name): italic")
                    }
                }
            }
            if let problem = editor.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundColor(.red)
            }
            Spacer(minLength: 0)
            Text("Changes are saved right away and apply to the next copy.")
                .font(.caption)
                .foregroundColor(.secondary)
            HStack {
                Button("Undo Changes") { editor.useLook(of: editor.opened) }
                    .help("Go back to the colors from when you opened this window")
                Button("Use Default Colors") { if let defaults { editor.useLook(of: defaults) } }
                    .disabled(defaults == nil)
            }
        }
    }
}

/// Shows the highlighted code at its real size on the slide background.
struct CodePreview: NSViewRepresentable {
    let text: NSAttributedString

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isEditable = false
        view.isSelectable = false
        view.backgroundColor = StyleWindow.slideBackground
        view.textContainerInset = NSSize(width: 16, height: 16)
        // Long lines scroll sideways instead of wrapping.
        view.isHorizontallyResizable = true
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        (scroll.documentView as? NSTextView)?.textStorage?.setAttributedString(text)
    }
}

final class StyleWindow: NSObject, NSWindowDelegate {
    /// The slide color behind the preview, also used to check contrast.
    static let slideBackground = NSColor(srgbRed: 247 / 255, green: 248 / 255, blue: 249 / 255, alpha: 1)

    private let styleURL: URL
    private var window: NSWindow?
    private var editor: StyleEditor?

    init(styleURL: URL) { self.styleURL = styleURL }

    private static func makeView(_ editor: StyleEditor) -> StyleView {
        StyleView(editor: editor, defaults: AppDelegate.bundledStyleURL.flatMap { try? CodeStyle.load(from: $0) })
    }

    func show() throws {
        // A minimized window doesn't count as visible, but it must be reused, not replaced.
        if let window, window.isMiniaturized {
            window.deminiaturize(nil)
        } else if window?.isVisible != true {
            let editor = try StyleEditor(url: styleURL)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 500),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "R Highlighter Colors"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: Self.makeView(editor))
            window.delegate = self
            window.center()
            self.editor = editor
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func saveNow() { editor?.saveNow() }
    func reload() { editor?.reload() }

    func windowDidBecomeKey(_ notification: Notification) { reload() }

    func windowWillClose(_ notification: Notification) {
        saveNow()
        NSColorPanel.shared.close()
        editor = nil
    }

    /// Draws the window's content without putting it on screen.
    static func snapshot(styleURL: URL) throws -> Data? {
        let view = NSHostingView(rootView: makeView(try StyleEditor(url: styleURL)))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 500), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: image)
        return image.representation(using: .png, properties: [:])
    }
}
