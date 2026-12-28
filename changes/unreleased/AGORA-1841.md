### Added

- **A canvas window needs nothing installed on Windows, and only libX11 on Linux and the BSDs** (AGORA-1841). `stdlib/ext/canvas.nu` opened a window only where the toolchain had been built with SDL2's headers, which no release archive is: every canvas program of an installed toolchain ended with "no SDL2 back-end". `stdlib/canvas.c` has a Win32 back-end (user32 and gdi32) and an X11 one (libX11, loaded when a window is opened) now. On Windows it links under the bundled zig too, which was refused before. A toolchain built where SDL2 is goes on using it, and macOS needs it.
- **`( canvas_try_open w h )`** answers `F` when a window cannot open, for a program that can do without one; `canvas_open` panics as before. **`( canvas_title title )`** names the window.

### Changed

- **`canvas_mouse_x` and `canvas_mouse_y` are always a pixel of the framebuffer** natively. With the button held and the cursor dragged out of the window they could be outside it.
- **`canvas_mouse_btn` tells of a click that began and ended between two frames** natively. A program that draws slowly used to miss it.
- **A canvas call on a toolchain without a window back-end no longer ends the process** from inside C: `canvas_open` panics, which `recover` sees, `canvas_sleep` still waits, and the other calls do nothing. Nor does a window that the X server refuses end it.
