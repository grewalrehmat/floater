# Floater

Floater is a small native macOS app switcher. Press **Command–Escape** to open a radial wheel of running apps, choose an app, then browse its windows. Use the arrow keys to move and Return to activate; Escape goes back or closes the switcher.

Floater supplements Mission Control. macOS keeps control of the three-finger trackpad gesture, so this app does not replace or intercept that system gesture.

Floater stays available as a menu bar app when its switcher is closed. **Command–Q is ignored** so it remains running; choose **Quit Floater** from the menu bar menu when you want to exit. To have it launch when you sign in, open **Settings…** from the Floater menu and turn on **Start at Login**. macOS may ask you to approve it in **System Settings → General → Login Items**.

## Requirements

- macOS 14 or later
- Xcode Command Line Tools, which provide `swiftc`, `lipo`, and `codesign`
- Apple Silicon or Intel Mac

## Build and install on your Mac

In Terminal, from a checkout of this repository:

```sh
xcode-select --install
./build-app.sh
open outputs/Floater.app
```

The build creates a universal app for Apple Silicon and Intel in `outputs/Floater.app`. If a valid Apple Development or Developer ID Application identity is available in your Keychain, the script uses it. You can choose another local identity with `FLOATER_SIGNING_IDENTITY`. If no identity is available, the app is ad-hoc signed for local use.

To install it, drag `outputs/Floater.app` into **Applications**. For an ad-hoc signed build, macOS may show a first-open warning; Control-click the app in Finder and choose **Open**. Screen Recording and Accessibility permissions are per Mac and must be granted on each system.

## Create an installable archive

```sh
./package-app.sh
```

The script builds the app and creates `outputs/Floater-macos-universal.zip`. Copy that archive to another Mac, unzip it, and move the app into Applications. The archive is ignored by Git and is not part of source pushes.

For public distribution, sign with a **Developer ID Application** certificate and notarize the app with Apple. Set the identity without putting it in source control:

```sh
export FLOATER_SIGNING_IDENTITY="Developer ID Application: Your Name (TEAMID)"
./build-app.sh
```

Create a temporary archive for notarization, then staple the accepted ticket and package the final app:

```sh
ditto -c -k --sequesterRsrc --keepParent \
  outputs/Floater.app outputs/Floater-notarization.zip
xcrun notarytool submit outputs/Floater-notarization.zip \
  --keychain-profile FloaterNotary --wait
xcrun stapler staple outputs/Floater.app
./package-app.sh --no-build
```

Create the `FloaterNotary` profile once with `xcrun notarytool store-credentials`. The profile keeps Apple credentials in the local Keychain. Never commit signing certificates, private keys, provisioning profiles, notarization credentials, or signed app bundles.

## Permissions

- **Screen Recording** enables window preview images. Floater keeps captured images in memory and does not save them. After granting access, quit and reopen Floater.
- **Accessibility** is optional. It lets Floater ask a target app to raise a particular window; app-level switching still works without it.
- The bundle identifier is now `com.codex.Floater`; macOS may treat this renamed app as a new app and ask you to grant these permissions again.

## Privacy and limitations

- Floater lists running foreground apps, including apps whose windows are hidden, minimized, or on another Space.
- Window names and activation depend on what each app exposes to macOS.
- Browsers are listed by window. Floater does not enumerate individual tabs.
- The shortcut is fixed to Command–Escape.
- Start at Login is optional and managed by macOS Login Items.
- Capturing previews and raising windows rely on separate macOS privacy permissions.

## Development

```sh
swift build
```

`build-app.sh` builds the complete `.app` bundle and universal executable. Build outputs, archives, local signing material, and machine-specific configuration are excluded by `.gitignore`.
