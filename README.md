# Spinopelvic Analyzer

Desktop application (Windows and macOS) for spinopelvic parameter measurement.
Research use only.

## Features
- Measure PI, PT, SS, LL, SVA (if a distance annotation is included when saving the image.)
- Simple UI
- Desktop executables included (Windows and macOS)

## Download

Prebuilt apps are attached to each [GitHub Release](../../releases):

- **Windows** – `spinopelvic-windows-<version>.zip`
- **macOS** – `spinopelvic-macos-<version>.zip`

## macOS

Requires macOS 12 (Monterey) or later.

Release builds published from CI are signed with a Developer ID certificate and
notarized by Apple, so they open normally.

If you build the app yourself, the local build is unsigned. To open it the first
time, right-click the app and choose **Open**, or clear the quarantine flag:

```sh
xattr -dr com.apple.quarantine "spine_app.app"
```

## Building from source

```sh
flutter pub get
flutter build windows --release   # -> build/windows/x64/runner/Release/
flutter build macos --release     # -> build/macos/Build/Products/Release/spine_app.app
```
