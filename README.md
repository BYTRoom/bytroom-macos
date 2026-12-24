# BytRoom for macOS

BytRoom is a macOS menu-bar companion with a bottom-left corner launcher, BYTSearch, BYTClip, and BYTNext.

## Set up from Git

You need macOS 13 or later, Git, Xcode Command Line Tools, and permission to access this private GitHub repository. A paid Apple Developer membership is **not** required for a local build. The build uses the architecture of the Mac on which you run it.

1. Install Apple's command-line tools if needed:

   ```sh
   xcode-select --install
   ```

   If they are already installed, macOS will say so. Accept the Xcode license if prompted by the tools.

2. Clone the repository and select the development branch:

   ```sh
   git clone https://github.com/BYTRoom/bytroom-macos.git
   cd bytroom-macos
   git switch dev
   ```

   GitHub must grant your account access to the private repository. For HTTPS Git access, use GitHub's supported authentication method; GitHub account passwords do not work as Git passwords.

3. Build a local app and open it:

   ```sh
   ./scripts/build-local.sh
   open "build/BytRoom Local.app"
   ```

   The script builds the app and its resources, creates an app bundle at that path, and signs it ad hoc for **local development only**. It does not notarize the app or make a distributable installer. Run it again after pulling source changes. Quit an older running copy before rebuilding or launching the new one so you don't have duplicate instances.

4. Find the BytRoom icon in the menu bar, or move the pointer to the bottom-left corner of a display. Choose Settings, BYTSearch, BYTClip, or BYTNext. Closing a tool window leaves the app running in the menu bar; use its menu-bar icon to quit. On first launch BytRoom attempts to enable **Start at login**. You can change that in BytRoom Settings or macOS System Settings → General → Login Items & Extensions. macOS may require approval. If you move the app or rebuild it with a different signature, check the login item again.

5. For device features, open the corner's **Settings**, turn on device connections, and accept local-network access if macOS asks. On Android, open BytRoom Settings on the same network, select the other device, and accept the connection. Enable clipboard sync on both devices if desired. The devices' identities are not verified; use a trusted network and accept only requests you expect.

To update the local checkout later:

```sh
git switch dev
git pull --ff-only origin dev
./scripts/build-local.sh
open "build/BytRoom Local.app"
```

## Troubleshooting

- If cloning fails, confirm your GitHub account has been granted access to the private repository and authenticate Git. Never paste access tokens into issues or documentation.
- If `xcode-select` or Swift is missing, install Xcode Command Line Tools and retry.
- If the corner launcher is missing, confirm the app is running and use its menu-bar icon. Quit older copies before opening a new build.
- If nearby devices do not appear, keep both apps running on the same network, enable device connections, and check macOS Local Network permission in System Settings. A disconnected device must be connected again; automatic reconnection is not currently implemented.
- Android restricts reading clipboard copies made in other apps while BytRoom is in the background. Return to BytRoom or use Android's Share to BytRoom action. Clipboard synchronization must be enabled on both devices.
- The local app is ad-hoc signed and is not notarized. It is for running from your own trusted source checkout, not distributing to other people. A downloaded or copied app can still trigger macOS security checks; do not disable Gatekeeper.

## Tools and privacy

BYTSearch searches the selected folder and its descendants. BYTClip keeps up to 30 copied text or image items in memory until the app quits; Settings can pause or clear that history. BYTNext sends files up to 6 MiB after the recipient chooses where to save them. Clipboard sync is optional. Copied content can be sensitive, and device identities are not authenticated.

## Signed distribution

A public DMG must be built using a Developer ID Application certificate and Apple notarization. This is separate from local Git setup; see `scripts/package-dmg.sh`. Do not distribute the local ad-hoc build as a verified release.
