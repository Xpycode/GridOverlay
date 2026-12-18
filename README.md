# GridOverlay

GridOverlay is a macOS menu bar app for checking alignment in screenshots. It draws guides across one display while you work in the app underneath. It opens with the grid hidden.

## Using the grid

1. Move the pointer to the display you want to inspect. Press **Control-Option-Command-G** to show the grid. The same shortcut hides it.
2. Press **Control-Option-Command-N** for **Next Grid**. A label at the top center of the display shows the layout name and its place among your favorites for two seconds, for example **8-Point Spacing · 2/4**. The default cycle is Center Lines → 8-Point Spacing → 12 Columns → Baseline. In **Settings → Grid**, use **Include in Next Grid** to change your favorites. Cycling while the guides are hidden previews the selection on the display under the pointer.
3. Use the menu bar to pick a layout or **Line Color**. The blue, white, black and red swatches keep your current line weight and opacity. **Custom Color…** opens the color picker. Weight and opacity are in **Settings → Appearance**. Use **Settings → Shortcut** to change, clear or restore any of the three global shortcuts.

## Choosing a layout

| What you want to check | Layout |
| --- | --- |
| Padding around controls and distances between them | **8-Point Spacing** has a stronger line every 32 points. **Square Grid** has 64-point cells. |
| Column edges and the spaces between them | Choose **12 Columns**, then adjust the count, side margins and gutter width in Grid Settings. The menu shows the configured column count. |
| Text across labels or columns | **Baseline** draws horizontal guides. Adjust their interval and distance from the top of the display in Grid Settings. |
| Tile alignment and overall proportions | Choose **Modular Grid**, **4 × 4**, **Rule of Thirds** or **Center Lines** directly from the menu. |
| Image composition, illustration or cropping | **Composition and Framing** includes Golden Ratio, Golden Spiral, Harmonious Triangles, Isometric, Aspect-Ratio Frames and Title and Action Safe Areas. |

Use **New Layout…** in Grid Settings to save a named row-and-column grid. It appears under **Saved Layouts** in the menu and can be included in the shortcut cycle.

## Copying an alignment screenshot

Press **Control-Option-Command-4**, or choose **Capture with Grid…** in the menu bar. On the display with the guides, drag an area or press **Space** and click the desired window. Press **Escape** to cancel. A grid shown just for this command hides again when the picker closes.

GridOverlay asks the macOS picker to skip the guide panels when highlighting a window. If your version of macOS highlights only a thin guide, move into the adjacent cell until the whole window highlights, or drag a region.

The image goes directly to the clipboard. Press **Command-V** to paste it into a document or message. The native picker copies the visible screen pixels inside the selection, including guides and any content covering the target. If macOS requests screen recording access, the request applies to capture.

The usual **Command-Shift-4** shortcut follows your macOS screenshot settings. Press **Space** and click for an isolated window without the guides. The [project state](docs/PROJECT_STATE.md) tracks live capture checks.

## Building and checking

Requires macOS 15 or later. Open **GridOverlay.xcodeproj** in the following folder.

```text
/Users/sim/ProgrammingProjects/1-macOS/GridOverlay/01_Project
```

The project is self-contained and has no package downloads. These commands regenerate it after adding source files, build a Release app and run the headless checks.

```sh
cd /Users/sim/ProgrammingProjects/1-macOS/GridOverlay
xcodegen generate --spec 01_Project/project.yml
xcodebuild -project 01_Project/GridOverlay.xcodeproj -scheme GridOverlay -configuration Release -destination 'generic/platform=macOS' -derivedDataPath 04_Exports/BuildData build
bash 01_Project/check.sh
```

The checks cover persisted layouts, line geometry, per-pixel compositing, shortcut replacement and capture process handling. They use isolated preferences and a stand-in for the screenshot picker.
