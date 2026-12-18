# GridOverlay

In implementation · December 18, 2026

## Purpose

Compare edges, spacing and alignment in a saved screenshot. The image must retain the grid after the overlay is hidden, including when someone opens it on another Mac.

Contour already provides a click-through guide for framing a target rectangle. GridOverlay takes the simpler full-display approach. It opens without a main window, and the same global shortcut shows or hides the current grid while another app has focus.

## First use

1. Open a layout to inspect and place the pointer on its display.
2. Press the recorded shortcut. Guides span that display. Click or drag in the underlying app to adjust the layout.
3. Use Capture with Grid to copy the visible pixels. Drag an area, or press Space and click a window or another selectable item such as a menu. For an ordinary macOS capture, Command-Shift-4 uses the system destination and Space selects an isolated window.
4. Hide the overlay and paste the GridOverlay image into a document. The guides and the underlying content must appear together at the same intersections seen on screen.

## Controls

Use a menu bar item for Show/Hide, Settings and Quit. Keep the drawing surface click-through across the entire display. Use the native tabbed Settings organization found in CountClockWise and LaunchAway.

| Tab | Proposed first-version controls |
| --- | --- |
| Grid | Rule of thirds, center lines, square grid, and named custom layouts with evenly spaced rows and columns |
| Appearance | Line color, weight and opacity, applied to the visible grid |
| Shortcut | Record the global toggle, clear it or restore its default. Report registration conflicts and retain the previous working shortcut when possible. |

Remember the selected layout, line style and shortcut across launches. The proposed multi-display default is the display under the pointer when the user shows the grid. It stays there while the user moves the pointer.

## Acceptance

- Given two visible layout edges and a grid line crossing them, when the user drags a region with Command-Shift-4, then the saved image shows the line crossing the same edges after GridOverlay quits. Repeat with the grid hidden and check that the line disappears.
- Given a window whose top-left corner falls between grid intersections, when the user invokes Capture with Grid, presses Space and clicks the window, the pasted image contains the intended window with grid lines at their original offsets from its edges. Moving the window sideways by a fraction of a grid cell before a second capture must change those offsets. With ordinary Command-Shift-4 and Space, an isolated window without guides is the accepted result.
- Given a guide crossing over a window, when the user points directly at the crossing in Space mode, the picker should highlight the entire underlying window. Clicking there should copy the window with the crossing visible at its original offset.
- Given an open menu that the macOS picker can select, when the user invokes Capture with Grid, presses Space and clicks the menu, the pasted image contains the intended menu with the crossing guides.
- Given a visible grid, when the user clicks a control or drags a window underneath a line, then the underlying app receives the input. Showing or hiding the grid preserves keyboard focus.
- Given a custom row-and-column layout, when the user changes its line style and relaunches, then the menu bar and shortcut can show the same layout with those settings.
- Given a replacement shortcut, when the user records it and switches to another app, then it toggles the grid in both directions. An unavailable replacement produces an actionable message, and the menu bar toggle remains usable.

## Capture check

Start with a shareable AppKit overlay panel. Contour's release overlay requests capture exclusion, so its panel configuration needs changing for this use. A visible overlay in the running app alone cannot pass the capture check.

Use the native Screenshot tool on a disposable high-contrast layout. Save a dragged region, a picked window and a picked menu while shown, then hide the grid and inspect the three saved files. Check the target, line positions and window-edge offsets. The Space gesture isolates the selected target, so a separate grid panel can be missing even when it appears in the dragged region. Verify each workflow separately. [Apple's screenshot gestures](https://support.apple.com/en-us/102646)

The user selected a separate **Capture with Grid…** command. It invokes the system's interactive screenshot picker with its screen-pixel window option and copies the result to the clipboard. The user can drag an area or press Space and click a target. The selected rectangle includes any content visibly covering the target and preserves the display-relative grid alignment. The command has its own editable global shortcut. Verify the pasted region, window and menu images independently of the ordinary macOS captures.

## Quick access and guides approved December 18

The menu provides named swatches and a custom color picker. Applying a swatch preserves opacity and line weight. The editable **Next Grid** shortcut defaults to Control-Option-Command-N. It cycles through favorites in menu order on the original display and wraps. Users can include saved layouts, leave the cycle empty and choose a layout while the overlay is hidden. Existing custom layouts and recorded shortcuts survive the update.

The initial favorites are Center Lines, 8-Point Spacing with stronger 32-point lines, guttered columns, and Baseline. Column count, outer margins and gutter width are adjustable. Baseline spacing and the offset from the display top are adjustable. Additional choices include quarters, modular cells, golden ratio and spiral, harmonious triangles, isometric axes, aspect-ratio frames, and title/action safe areas.

Each Next Grid action briefly shows the selected layout and its one-based position among the current favorites, for example **8-Point Spacing · 2/4**. Center the click-through label near the top of the grid display. With the grid hidden, show the label alone on the display under the pointer. Repeated presses update the label and restart its two-second duration. Dismiss it when hiding the grid or starting Capture with Grid.

## Later update

Explore an explicit **Measure** mode. A first candidate lets the user mark two points on one display, read the horizontal and vertical gaps in screenshot pixels, and keep the labels visible for a capture. Escape would return to click-through alignment. Evaluate this with a real spacing check before designing additional measuring tools.
