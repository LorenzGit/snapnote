# SnapNote

Mark up an image and share it with a note. On Mac, capture a region of the screen with a shortcut. On iPhone or iPad, open an image directly from the share sheet.

![SnapNote annotating its built-in sample](docs/screenshot.jpg)

## iPhone and iPad

Open a photo or screenshot, tap **Share**, then **Edit in SnapNote** in the actions list. You can also swipe to **More** in the row of apps and choose **SnapNote**. The editor opens in the share sheet. You can also start in SnapNote and choose an image from Photos, Files, or the clipboard.

- Pick a tool along the bottom in portrait or the side in landscape. On iPhones with a Dynamic Island, the tools sit on the opposite edge. Tap the chevron to hide or show the toolbar. Drag to draw an arrow, line, box, or ellipse. Tap to place a guide or text. Pinch to zoom and pan with two fingers.
- Choose **Move** to select and drag an annotation. Drag an arrow’s end handles to resize it or the middle handle to bend it. Tap **Style** (the palette) for ink, size, arrow labels, text backgrounds, square or circle constraints, and guide options.
- Use **Loupe** to magnify a detail. Drag from the source to place the lens, then drag the lens to move it. The round handle resizes it. Once the source is outside the lens, drag the arrow tip or dashed source area to magnify a different detail. In **Style** on iOS or **Loupe settings** on Mac, turn **Show source arrow** on or off, choose a circle or rectangle, and set magnification to 4×, 6×, 8×, or 10×. The default is 6×.
- For an arrow or loupe, tap **Style** then **Add label**. Type your text and tap **Apply**. Tap **Edit label** to change it or clear the text to remove it. Labels and standalone text start with **Black background** on. A loupe label moves with the lens even when the arrow is hidden.
- Tap **Add image** (the photo with a plus) to choose one or more images from Photos or Files, or paste a copied image. Use **Move** to drag an added image, or drag a corner to scale it proportionally.
- With an added image selected, **Crop** trims just that image. Drag edges or corners, move the crop area, then tap **Apply**. Use **Reset** to recover the entire original. Tap **Layers** to select a covered image or change its stacking order. You can also open **Image Layers** from **Add image**.
- Draw or move any annotation past a photo edge to extend that side with white space. The PNG includes the extended canvas. On iPhone or iPad, pinch inward for more drawing room.
- Use **Note** to add a white footer beneath the image. Tap the footer to edit it, or clear its text to remove it. Use **Delete** to remove the selected mark. To crop or extend the entire canvas, tap **Move** to clear the selection, then **Crop**. Applying a canvas crop merges the marks into the image. Undo restores them during that editing session.
- Tap **X** on the toolbar to close the editor. If you have unsaved changes, choose **Save Draft and Close**, **Discard Changes**, or **Keep Editing**.
- Tap the **blue checkmark** to save a full-resolution PNG to Photos and keep an editable draft in SnapNote. The original image stays unchanged. To save only the draft, touch and hold the checkmark and choose **Save Draft and Close**.
- Use **Copy** to copy the result. To save a PNG to Files, touch and hold the blue checkmark and choose **Save PNG to Files**. The standalone app can also share the PNG to another app.

The iOS version builds from source for iOS 17 or later. Open [the iOS project](iOS/SnapNote.xcodeproj), choose the **SnapNote** scheme and an iPhone or iPad simulator, and run. For a device build, select a development team for the app and both extensions and provision their shared App Group (`group.local.snapnote.ios`). The Mac download below is a separate build.

## Mac download

Download the universal Mac app from [Releases](https://github.com/LorenzGit/snapnote/releases/latest). Requires **macOS 14 or later**, on Apple Silicon or Intel.

1. Unzip the download and move `SnapNote.app` to Applications.
2. Open SnapNote. This release is **not notarized**. If macOS blocks it, open **System Settings → Privacy & Security → Open Anyway** after attempting to launch it. See [Apple's instructions](https://support.apple.com/en-us/102445). Managed Macs may not allow this exception.
3. Press **⌘⇧2**, grant Screen Recording permission when prompted, and select a region. macOS may request an app restart after permission changes.

No account, network access, uploads, or analytics. Drafts and images stay on your device until you export them.

## Annotate

- Arrows with draggable endpoints, a curve handle, and custom multiline labels. Labels follow the tail direction, stay inside the image, and move smoothly while you drag.
- Click **Add label** beside the arrow or loupe tool to type a label. Shift+Return adds a line and Return applies the label. Click an existing label in the toolbar to edit or remove it.
- Freehand drawing, rectangles, ellipses, and colored multiline text.
- Arrow labels, loupe labels, and standalone text start with a black background. Toggle it in the label editor or with the **Text background** toolbar button. Black lettering appears white when the background is on.
- Full-image dotted guides with optional percentage labels. Vertical guides measure left to right; horizontal guides measure top to bottom. Labels stay inside the image.
- Shift-drag for circles and squares. Select marks to move them or change their color and size.
- A footer note that grows from one to five lines, then scrolls. Export adds it below the original image without side padding.
- Crop or extend with **C**. Drag edges inward to trim or outward to add black, then press Enter to apply. Repeat to trim first and add new black space afterward. Applying merges annotations into the image; Undo restores the previous editable state.
- Undo/redo, PNG saving, and clipboard copying at the image's original resolution.
- Hover controls for tooltips and shortcuts.

| Shortcut | Action |
| --- | --- |
| ⌘⇧2 | Capture a region from any app |
| V / A / P / R / E / T | Move / arrow / draw / box / ellipse / text |
| C | Crop / extend the image; Enter applies, Escape cancels |
| G | Place or drag a dotted guide |
| Shift+G | Switch guide direction, preserving its percentage |
| ⌘⇧P | Show/hide the selected guide percentage, or set it for new guides |
| ⌘⇧B | Toggle a black background for arrow labels, loupe labels, or regular text, including while typing |
| Shift+Enter | Add a line while typing an annotation |
| Enter or click outside | Finish annotation text and return to Move |
| Escape | Cancel text or deselect a mark |
| Delete | Delete the selected mark |
| [ / ] | Decrease / increase stroke or text size |
| ⌘K | Ink colors |
| ⌘⇧L | Edit the label for an arrow or loupe |
| ⌘⇧N | Show/hide the footer note |
| ⌘Z / ⌘⇧Z | Undo / redo |
| ⌘⇧C | Copy annotated image and footer |
| ⌘S | Save PNG |
| ⌘O / ⌘V | Open / paste an image |
| ⌘, | Settings |
| ⌘Q | Quit |

Closing the window keeps the capture shortcut active and the current edit in memory. Reopen SnapNote to return to it. The More menu includes an optional launch-at-login toggle and Quit. Apple's ⌘⇧4 is unchanged.

## Build from source

Use Xcode with Swift 5.9 or later on macOS 14+. There are no third-party dependencies.

```sh
git clone https://github.com/LorenzGit/snapnote.git
cd snapnote
swift test --disable-sandbox
bash scripts/build.sh --unsigned
```

The explicit unsigned mode creates an ad-hoc-signed universal app and ZIP under `dist/`. Ad-hoc signing provides code integrity, not a verified developer identity. These builds are not notarized; capture permission may need to be granted again after an update.

For stable local signing, configure the ignored files described in `scripts/signing.conf.example`, then run `bash scripts/build.sh`. That path requires your chosen certificate, refuses identity fallback, and updates `build/SnapNote.app` only after verification. Keep that app's identity and location consistent between local builds.

Save your work and quit SnapNote with ⌘Q before rebuilding locally. The build refuses to replace a running app because macOS can lose track of its capture permission when the old executable disappears.

## Mac limits

- One image at a time. Opening or capturing another replaces the current edit.
- Edits survive closing the window, but not quitting. Saved PNGs flatten annotations and the footer; there are no editable project files yet.
- The capture shortcut is fixed. No capture history, blur, or automatic updates.
- The public build requires a Gatekeeper exception. Future notarized releases require a Developer ID certificate and Apple's notarization service.

## Contributing and license

See [CONTRIBUTING.md](CONTRIBUTING.md). Licensed under [MIT](LICENSE).
