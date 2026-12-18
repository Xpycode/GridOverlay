# GridOverlay

GridOverlay is a Swift 6 AppKit menu bar utility for macOS 15 and later. Its guides must stay click-through, preserve the underlying app's focus and keep their original display-relative alignment in captures. The grid targets the display under the pointer when shown.

The [README](README.md) contains the supported build and hostless check commands. XcodeGen owns the Xcode project. The checked-in project can build without running XcodeGen. Keep checks outside the app target.

Inspect the saved image before claiming a capture mode works. Running the screenshot utility or a real Carbon shortcut test can affect the active login. Use the hidden Atlas helper for live checks and the isolated picker and shortcut driver for automated checks.

Use the shared Directions commands at `/Users/sim/ProgrammingProjects/0-DIRECTIONS/__DIRECTIONS/commands`. The current [project state](docs/PROJECT_STATE.md) links the selected plan.

Repo/git: https://github.com/Xpycode/GridOverlay (public, `main`). Build outputs in `04_Exports/` are not tracked.
