# GridOverlay decisions

## December 18, 2026 · Use the native picker for Capture with Grid

The user checks alignment in saved images and often selects a window with Space. A screenshot that isolates another app's window can omit separate guide panels. Replacing the system-wide Command-Shift-4 shortcut would also affect ordinary screenshots.

GridOverlay keeps a separate, user-approved capture command. The installed macOS screenshot utility documents an interactive mode, a switch to use visible screen pixels inside window bounds and a switch to use the user's capture preferences. This keeps the familiar selection gesture and avoids maintaining a second target picker. A window crop includes visible occlusions. Pixel alignment and menu targeting remain live acceptance criteria.

## December 18, 2026 · Drawing dense guides for window picking

The original layouts use a narrow, nonactivating panel for each guide. This leaves real gaps between panels for the system window picker. Fine 8-point spacing on a large display would require hundreds of windows, and a single panel enclosing a spiral would also enclose most of the target window.

For dense or curved guides, GridOverlay builds a grayscale coverage mask at display resolution and draws it in panels. Around the pointer, it uses smaller panels covering the occupied points, leaving the space between marks open. The patch can move while the mask stays anchored to the display. The screen picker still needs a live check when the pointer moves quickly and when it sits directly on a guide. Sparse full-length guides continue to use individual strips.

## December 18, 2026 · Exclude guide panels from native window selection

The user could select a guide border in 0.2.1. The native picker on the development Mac recognizes the undocumented per-window property `IgnoreForScreencaptureWindowSelection`. Build 0.2.2 sets it on each guide panel when a valid window number is available. This keeps the existing drag and Space gestures and samples the visible screen pixels, including guide intersections. Hiding the grid for selection and redrawing it after capture would require reconstructing the crop and its display coordinates.

The app looks up the two WindowServer functions at runtime. Missing functions or rejected property writes leave the existing gaps between guide strips available for picking. Rendering and Settings windows retain their original behavior. A live clipboard capture on a guide crossing is the acceptance gate. Another window manager documents using the same property for visible borders. [OmniWM architecture](https://omniwm.app/developers/architecture/)

## December 18, 2026 · Reuse one guide window when the picker accepts exclusion

The user noticed an occasional pause when switching layouts. In the 6K simulation the 8-Point Spacing geometry required 77 panels at the sampled pointer position, and Isometric required 96. Version 0.2.4 first requests picker exclusion on a one-point panel. On success it expands the panel to the grid display, verifies its current window number and redraws subsequent layouts in place. If exclusion is unavailable or rejected, it uses the previously tested strips and pointer openings. The user subsequently confirmed faster switching on this build. Space selection on a crossing still needs a live check. [Offscreen comparison](../04_Exports/Validation/0.2.4-6/layout-timing.txt)
