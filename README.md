# screenShot

A native macOS 14+ app for capturing, annotating, and measuring screenshots. It also recognizes English text and QR codes.

## Install with Homebrew

For Apple Silicon or Intel Macs running macOS 14 or later, run

```sh
brew tap glasss13/screenshot https://github.com/glasss13/screenShot.git
brew trust --cask glasss13/screenshot/screenshot
brew install --cask glasss13/screenshot/screenshot
open /Applications/screenShot.app
```

You can also download the [latest release](https://github.com/glasss13/screenShot/releases/latest). Releases are signed with a local development certificate and are not notarized. macOS may require first-launch approval in **System Settings → Privacy & Security**.

Grant **Screen & System Audio Recording** access for screen capture and **Accessibility** for automatic scrolling. Opening an existing image requires neither permission.

## Build from source

Install Apple’s Command Line Tools and either `rcodesign` or Nix. With Nix, the first build fetches `rcodesign` automatically.

- `make run` builds and opens `dist/screenShot.app`.
- `make build` creates the signed app without launching it.
- `make release` creates signed Apple Silicon and Intel ZIP files in `dist/` and prints their SHA-256 checksums.
- `make test` runs the capture, editor, keyboard, and window tests. The live capture test uses a synthetic window and skips if the runner lacks screen access.

Local builds keep the same bundle identifier and signing identity across renames and rebuilds. The signing key lives under `~/Library/Application Support/<bundle identifier>/Signing/` and should stay private. To sign with a Keychain identity instead, set `CODESIGN_IDENTITY`. Changing the identity may require new permission grants.

## Capture

| Shortcut | Action |
|---|---|
| ⇧⌘1 | Capture the display under the pointer |
| ⇧⌘4 | Freeze the displays and select an area |
| ⌃⌥⌘O | Select a region and copy recognized text or QR contents |

Closing the last window hides screenShot from AltTab2 and leaves the global shortcuts active. Click the Dock icon to reopen the app. Pinned screenshots stay visible.

If another app uses a shortcut, the remaining shortcuts stay active. Free the shortcut, then choose **Settings → Hotkeys → Retry**.

During area selection, hold Z for 10× magnification or tap L to toggle the lens. Hold Command for fine movement or Shift for a square. Use arrows or WASD to nudge, Space to switch to a window, and Escape to cancel.

The **Capture** menu also offers window capture, repeat area, a three-second delay, scrolling in either direction, and clipboard import. Press Escape to stop scrolling. Adjust the scrolling speed and maximum height in **Settings → General**.

## Editor preferences

In **View → Customize Toolbar…**, drag tools to reorder them or uncheck buttons to hide them. Hidden tools keep their keyboard shortcuts. Tools that don’t fit appear in the **…** menu.

**Settings → General → Add date and time to new captures** is off by default. When enabled, the timestamp appears in the bottom-right corner of new screenshots. Move, edit, or delete it like any text annotation. Imported images and restored history stay unchanged.

## Editing

| Action | Control |
|---|---|
| Select and crop | V, drag a selection, then Return |
| Move a selection | Arrows, with Shift for 10-point steps |
| Resize a selection | ⌘ + arrows, with Shift for 10-point steps. Option + arrows also work |
| Change all four edges | [ to shrink or ] to grow, with Shift for 10-point steps |
| Select flat areas | Command-click a flat area |
| With a selection active | A trims uniform margins, B pixelates, C copies the average HEX color, Delete erases |
| Recognize selected text or QR | ⌘O |
| Annotate | A arrow, T text, R rectangle, O oval, L line, D freehand, C counter |
| Emphasize | H highlight, S spotlight, M magnifier, B blur or erase |
| Measure | Hold 1 or a horizontal arrow, or 2 or a vertical arrow. Move to measure, scroll to change sensitivity, click to place |
| Place guides | Hold ⌥S for vertical or ⌥D for horizontal, then click |
| Color | Tab for HEX, Shift-Tab for the darkest nearby pixel |
| Pan | Space-drag, right-drag or trackpad |
| Zoom | ⌘+ and ⌘−, Shift + plus/minus, Z-click or Z-drag |
| Fit, actual size, selection | ⌘1, ⌘0, ⌘2 respectively |
| Inspect selection corners | Q top left, W bottom right |
| Copy, cut, paste and duplicate an object | ⌘C, ⌘X, ⌘V, ⌘D or Option-drag |
| Change object properties | ⌘Return converts a ruler to a two-ended arrow, or toggles freehand variability or highlighter caps |
| Adjust smoothness | Option + up/down with a freehand stroke selected |
| Set opacity | 1–9 with a spotlight or pasted image selected |
| Rasterize | ⇧⌘R |
| Undo and redo | ⌘Z and ⇧⌘Z |
| Copy and hide | ⇧⌘C or Escape after deselecting. ⌘C on a selection keeps the editor open |
| Save and Save As | ⌘S and ⇧⌘S |
| Open a file or clipboard image | ⇧⌘O or ⇧⌘V |
| Pin and print | ⌘P and ⇧⌘P |
| Restore history | ⌘[ and ⌘] |
| Settings, close, close all | ⌘, and ⌘W and ⌥⌘W |

Hold Command during arrow drawing to reverse direction. Hold Space partway through a drag to reposition the shape. When typing in a text field, ordinary letters remain text. The three assigned capture shortcuts are the only global bindings.

Select objects to change color, size and style. Drag the middle handle on an arrow to bend it. Option bypasses alignment with similar objects. Drag the file icon between Pin and Select to export a file directly to another app.

## Files and history

Captures open in the editor at their original resolution. The default save location is the Desktop. Change it under **Settings → Save**. Automatic format selection uses color variety and transparency to choose PNG or JPEG.

History keeps up to six editable documents with undo data in the macOS cache. Exported files are flattened. Original pixels may still exist in local history. Avoid relying on pixelation or text detection for confidential redaction.
