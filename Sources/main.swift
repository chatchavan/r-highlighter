import AppKit

let arguments = CommandLine.arguments
if arguments.dropFirst().first == "--test" {
    exit(SelfTest.run() ? 0 : 1)
}
if arguments.count == 4, arguments[1] == "--rtf" {
    // RHighlighter --rtf code.R code.rtf
    do {
        guard let url = AppDelegate.bundledStyleURL else { throw CodeStyle.Problem("style.json is missing from the app") }
        let code = try String(contentsOfFile: arguments[2], encoding: .utf8)
        try CodeStyle.load(from: url).rtf(code)?.write(to: URL(fileURLWithPath: arguments[3]))
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
if arguments.count == 3, arguments[1] == "--snapshot" {
    // RHighlighter --snapshot window.png draws the colors window to a file, without showing it.
    _ = NSApplication.shared
    guard let url = AppDelegate.bundledStyleURL, let png = try? StyleWindow.snapshot(styleURL: url),
          (try? png.write(to: URL(fileURLWithPath: arguments[2]))) != nil else { exit(1) }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
