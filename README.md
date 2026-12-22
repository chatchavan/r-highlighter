# R Highlighter

A Mac menu bar app that colors R code on its way from RStudio to Keynote. Copy code in RStudio, paste it into a slide,
and it arrives with syntax highlighting.

![The colors window: a color picker for each kind of code, next to a preview](docs/colors-window.png)

The app adds a styled version next to the plain text on the clipboard, so pasting back into RStudio still gives plain
code. Single words and ordinary sentences stay plain.

## Install

You need macOS 13 or later, on an Intel or Apple silicon Mac.

1. Download the zip file from the [Releases page](https://github.com/chatchavan/r-highlighter/releases). It's under
   Assets.
2. Unzip it, move R Highlighter to Applications and open it.
3. The app isn't notarized by Apple, so macOS may block it the first time. To allow it, go to
   System Settings > Privacy & Security and click Open Anyway.
4. If macOS asks about clipboard access, allow it.

### Build it yourself

This needs Apple's command line tools (`xcode-select --install`).

```sh
git clone https://github.com/chatchavan/r-highlighter.git
cd r-highlighter
./build.sh
```

This builds `build/R Highlighter.app` for Intel and Apple silicon and runs the automatic checks.

## Use

Copy code in RStudio, then paste it into Keynote with ⌘V. The menu bar icon has the rest:

- **Highlight Code Copied from RStudio** turns automatic highlighting on or off.
- **Highlight Clipboard Now** styles code copied from any other app.
- **Make Clipboard Plain Text** removes the styling.
- **Text Size** sets the size of the pasted code.
- **Edit Colors…** opens color pickers with a live preview.
- **Open Settings File** opens `style.json`, where you can also change the font.
- **Open at Login** starts the app when you log in.

To change the sizes in the menu, edit the `"sizes"` line in the settings file:

```json
"sizes": [16, 18, 20, 24],
```

The settings file is at `~/Library/Application Support/R Highlighter/style.json`. Changes apply to the next copy.

## Privacy

Automatic highlighting reads the clipboard's content only when RStudio is in front, or was a moment before. Nothing is
logged, stored or sent anywhere.

## License

[MIT](LICENSE)
