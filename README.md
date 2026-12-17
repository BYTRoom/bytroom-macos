# BytRoom for macOS

A native menu-bar companion. Move the pointer to the bottom-left corner to open the launcher, or use the menu-bar icon. Choose Clean My PC to pause keyboard input while cleaning; click Finish cleaning to restore it. The menu bar also offers a stop control.

## Build and run

Requires macOS 13 or later and Xcode command-line tools. Run `./build.sh`, then open `build/BytRoom.app`. Grant BytRoom Accessibility access in System Settings when prompted, then start cleaning again. Keep the app at a stable path so macOS can remember permission. Haptic feedback depends on supported hardware.

Keyboard protection uses a session event tap and may not block system-reserved shortcuts or input on secure system screens. It stops when the app quits or the event tap is interrupted. The pointer remains usable throughout.

## Clipboard and settings

The clipboard icon opens the last 30 copied text and image items. Select an item to copy it again, or use the save button on an image to save it as a PNG (Desktop is the default). Images larger than 20 MB encoded as PNG are not kept. History is held only in memory until the app quits; it may include sensitive copied content. Use Settings to pause collection or clear the history. Clipboard monitoring begins while BytRoom is running.
