<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Shotpad icon">
</p>

<h1 align="center">Shotpad</h1>

<p align="center">
  Your screenshots, one shortcut away. Press <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>'</kbd> anywhere, grab the shot you just took, and drag it where it needs to go.
</p>

<p align="center">
  <img alt="macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple">
  <img alt="Swift 5.9" src="https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white">
  <img alt="No dependencies" src="https://img.shields.io/badge/dependencies-none-brightgreen">
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue">
</p>

## Why

You take a screenshot to send it somewhere: a chat, a bug report, a prompt. Then you have to find it. It's buried on a cluttered Desktop, or in a folder you have to open in Finder, sort by date, and dig through. Shotpad is a floating panel that shows your screenshot folder as a grid, newest first, over whatever you're doing. Preview with <kbd>Space</kbd>, drag the file out, and the panel gets out of the way.

Shotpad is a sibling of [Quotepad](https://github.com/Ohjackson/Quotepad) (<kbd>⌘</kbd> <kbd>'</kbd>): same kind of panel, same menu-bar life, its own shortcut.

## Features

- **Global hotkey.** <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>'</kbd> toggles the panel from any app, on any Space, even over full-screen apps. It's matched by key position, so it works with any input source (Korean included). Pick another shortcut in Settings.
- **A grid like Finder's.** Quick Look thumbnails, newest first. Click, <kbd>⇧</kbd>-click and <kbd>⌘</kbd>-click to select several, <kbd>⌘</kbd> <kbd>A</kbd> for all, arrow keys to move. The newest screenshot is selected when the panel opens, so <kbd>Space</kbd> or a drag works right away.
- **Quick Look.** <kbd>Space</kbd> opens the same preview Finder shows; arrow keys move through the grid while it's open.
- **Drag out.** Drag one or several screenshots into Finder, a browser, Slack, Mail, a terminal or any app that takes files. They go out as copies; the originals stay put. The panel stays open while you drag.
- **Copy, open, trash.** <kbd>⌘</kbd> <kbd>C</kbd> copies the files (pastes into chat apps, Finder and image editors), <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>C</kbd> copies their paths, <kbd>Return</kbd> or a double-click opens them, <kbd>⌘</kbd> <kbd>⌫</kbd> moves them to the Trash. Right-click for the same commands plus **Show in Finder**.
- **Always current.** The folder is watched: a new screenshot shows up the moment macOS saves it, and deleted ones disappear.
- **Works out of the box.** Shotpad shows wherever macOS saves your screenshots (the Desktop, unless you changed it) and follows it if that changes. No setup needed.
- **Screenshots only.** macOS marks what <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>3</kbd>/<kbd>4</kbd>/<kbd>5</kbd> save, so on a busy Desktop Shotpad shows just your screenshots and screen recordings, whatever they're named.
- **Guides you to a tidy folder.** If screenshots land on the Desktop, a note above the grid offers to save them to a folder of their own (`~/Desktop/screenshot`) in one click. If you pick a folder macOS doesn't save to, it tells you and offers to fix that.
- **Stays out of the way.** Lives in the menu bar, hides when you click elsewhere (optional), remembers its size and place. You can hide the menu bar icon too and open Shotpad with the shortcut alone.
- **No special permissions.** Shotpad never captures the screen itself, so it doesn't ask for Screen Recording. It only reads the folder you point it at.
- **Tiny.** One Swift package with AppKit and nothing else.

## Install

Requires macOS 13 or later.

### Download

1. Download `Shotpad-<version>.dmg` from [Releases](https://github.com/Ohjackson/Shotpad/releases).
2. Open it and drag **Shotpad** onto **Applications**.
3. Shotpad isn't notarized by Apple yet, so the first launch is blocked. Open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**. You only need to do this once.

Look for the capture-corners icon in the menu bar, then press <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>'</kbd>.

### Build from source

You need the Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/Ohjackson/Shotpad.git
cd Shotpad
./scripts/build-app.sh --install   # builds and installs to /Applications
./scripts/make-dmg.sh              # or: builds build.noindex/Shotpad-<version>.dmg
```

The first time Shotpad reads your screenshots, macOS asks whether it may access your **Desktop** folder (that's where screenshots are saved unless you changed it). Click **Allow**. If you have an Apple Development certificate, the build script signs with it so macOS remembers the answer across rebuilds.

To start Shotpad at login, open Settings (the gear in the panel, or the menu bar icon) and turn on **Open at Login**.

## Usage

| Shortcut | Action |
| --- | --- |
| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>'</kbd> | Show / hide the panel (works everywhere; change it in Settings) |
| <kbd>Space</kbd> | Quick Look the selection (<kbd>Space</kbd> again closes it) |
| <kbd>←</kbd> <kbd>→</kbd> <kbd>↑</kbd> <kbd>↓</kbd> | Move the selection (add <kbd>⇧</kbd> to extend it) |
| <kbd>⌘</kbd> <kbd>A</kbd> | Select all |
| Drag on empty space in the grid | Select the screenshots inside the box |
| Drag | Copy the selected files into another app |
| Drag the top bar | Move the panel |
| <kbd>⌘</kbd> <kbd>C</kbd> | Copy the files |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>C</kbd> | Copy their full paths |
| <kbd>Return</kbd> / double-click / <kbd>⌘</kbd> <kbd>O</kbd> | Open in the default app |
| <kbd>⌘</kbd> <kbd>⌫</kbd> / <kbd>⌫</kbd> | Move to the Trash |
| <kbd>⇧</kbd> <kbd>⌘</kbd> <kbd>R</kbd> | Show in Finder |
| <kbd>⌘</kbd> <kbd>,</kbd> | Settings |
| <kbd>Esc</kbd> / <kbd>⌘</kbd> <kbd>W</kbd> | Hide the panel |

Shotpad lists PNG, JPEG, HEIC, TIFF, GIF, BMP, WebP and PDF files, plus screen recordings (MOV, MP4). It doesn't look into subfolders. With **Show screenshots only** on, it lists files macOS marked as screen captures (`kMDItemIsScreenCapture`), plus recordings named like macOS names them ("Screen Recording …").

### Settings

- **Folder.** **Where macOS saves screenshots** (the default) follows macOS's screenshot location; **A folder I choose** shows a folder of your own. When the two don't match, or screenshots land on the Desktop, a button (and the note above the grid) sets the screenshot location: it runs `defaults write com.apple.screencapture location-screenshot <folder>` (macOS 26 and later; also `location-screenrecording`, and `location` for earlier versions) and restarts the menu bar (`SystemUIServer`), so <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>3</kbd>/<kbd>4</kbd>/<kbd>5</kbd> save there. Settings shows where macOS saves screenshots now.
- **Show screenshots only.** On by default when the folder is the Desktop, off for a folder of its own.
- **Shortcut.** Click the shortcut and press a new one (it needs <kbd>⌘</kbd>, <kbd>⌃</kbd> or <kbd>⌥</kbd>, or a function key). <kbd>Esc</kbd> cancels; **Default** brings back <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>'</kbd>.
- **Thumbnail size**, **Hide when clicking elsewhere**, **Open at Login**.
- **Show icon in the menu bar.** Turn it off (or choose **Hide Menu Bar Icon…** in the icon's menu) to keep the menu bar clean. Shotpad keeps running: open it with the shortcut, and find Settings behind the gear in the panel. Opening Shotpad again from Applications brings the icon back.

> [!TIP]
> macOS holds a new screenshot in its floating thumbnail (bottom-right corner) for a few seconds before saving it. To have it in Shotpad immediately, press <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>5</kbd> → **Options** and turn off **Show Floating Thumbnail**.

> [!NOTE]
> The interface follows your Mac's language: English or Korean.

## Development

```bash
swift build            # debug build
swift test             # file filtering, sorting, selection, hotkey names, folder watching
swift scripts/make-icon.swift   # redraws Resources/AppIcon.icns and docs/icon.png
```

A debug build can run next to the installed app: `SHOTPAD_DATA_DIR=/tmp/shotpad-dev SHOTPAD_FOLDER=~/Pictures SHOTPAD_SHOW_ON_LAUNCH=1 .build/debug/Shotpad`. It still registers the global shortcut, so quit the installed copy first or expect a "couldn't use" alert.

## License

[MIT](LICENSE)
