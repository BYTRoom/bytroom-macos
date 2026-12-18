# BytRoom for macOS

A native menu-bar companion. Move the pointer to the bottom-left corner to open the launcher, or use the menu-bar icon.

## Build and run

Requires macOS 13 or later and Xcode command-line tools. Set `BYTROOM_SIGNING_IDENTITY` to a valid stable code-signing identity, run `./build.sh`, then open `build/BytRoom.app` from Finder. The build requires a stable identity and will not fall back to ad-hoc signing. Haptic feedback depends on supported hardware.


## BYTClip and settings

BYTClip opens the last 30 copied text and image items. Select an item to copy it again, or use the save button on an image to save it as a PNG (Desktop is the default). Images larger than 20 MB encoded as PNG are not kept. History is held only in memory until the app quits; it may include sensitive copied content. Use Settings to pause collection or clear the history. Clipboard monitoring begins while BytRoom is running.


## BYTSearch

Open BYTSearch, select a folder, and type a file or folder name. Results include nested items, including hidden files; symbolic links are skipped to keep the search within the chosen folder. Results are limited to 500, and unreadable folders are reported. Image and supported document thumbnails appear in the result list using macOS Quick Look. Click a result to open it in its default app or in Finder.
