# R Highlighter

A macOS menu bar app. When R code is copied in RStudio, it adds a styled (RTF) version to the clipboard, so the code
pastes into Keynote with syntax colors. The plain text stays on the clipboard, so pasting back into RStudio works.

## Build and test
- `./build.sh` builds `build/R Highlighter.app` for Intel and Apple silicon, runs the checks and makes a zip.
  It needs Apple's command line tools (`xcode-select --install`). There is no Xcode project and no dependency.
- `"build/R Highlighter.app/Contents/MacOS/RHighlighter" --test` runs only the checks, on a private clipboard.
- The same program with `--rtf samples/sample.R out.rtf` writes a styled file to look at.
- Quit the running app before replacing it. The app is signed only for local use, so macOS may ask again for
  clipboard access after each rebuild.
- `--snapshot window.png` draws the colors window to a file, without showing it.

## Files
- `style.json`: the default font, size, menu sizes (`sizes`) and colors. On first launch the app copies it to
  `~/Library/Application Support/R Highlighter/style.json`, and from then on reads only that copy.
- `Sources/RTokenizer.swift`: splits R code into pieces, and decides whether a copied text looks like code.
- `Sources/CodeStyle.swift`: reads the style and makes the RTF.
- `Sources/StyleWindow.swift`: the window with color pickers and a preview. It saves changes as they are made.
- `Sources/Clipboard.swift`: reads and writes the clipboard.
- `Sources/AppDelegate.swift`: the menu, and the timer that notices a new copy.
- `Sources/SelfTest.swift`: the checks. Add one for every bug you fix.

## Rules
- Default text colors need a contrast of at least 4.5:1 on the preview's slide background, F7F8F9.
- Automatic highlighting reads the clipboard's content only when the copy came from RStudio. Never log or store it.
- Joining the tokens must always give back the same code. Only line ends and non-breaking spaces are cleaned up.
- Support macOS 13 or later on both Intel and Apple silicon.
