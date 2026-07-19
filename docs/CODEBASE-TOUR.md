# Ooko codebase tour

## Start here

- `project.yml` — Xcode project source of truth
- `Ooko/App/OokoApp.swift` — composition root
- `Ooko/Features/RootView.swift` — setup/home gate
- `Ooko/Services/PhotoStore.swift` — private storage boundary

## Flow

`OokoApp` creates one `PhotoStore` and injects it into the SwiftUI environment.
`RootView` shows `ParentSetupView` until setup completes, then `HomeView`.

`ParentSetupView` requests camera permission while the parent is present.
`HomeView` presents `OokoCameraView`; `CameraController` owns the capture session
and photo output while `CameraPreview` renders the live preview layer.

Each capture saves immediately through `PhotoStore`, briefly overlays the frozen
frame, then slides it away to resume live capture. The camera thumbnail opens
the private `GalleryView`.

`GalleryView` reads metadata and generated thumbnails. `PhotoDetailView` loads
the original on demand and delegates deletion back to `PhotoStore`.

## Invariants and traps

1. Do not add `NSPhotoLibraryUsageDescription` or Photos framework calls.
2. Do not place storage paths in views.
3. Do not replace XcodeGen edits with manual pbxproj-only changes.
4. Camera is unavailable in Simulator; this is not an app failure.
5. App Store Connect upload requires the registered App ID.
6. `gsv-ios-kit` cannot be added while Ooko remains iOS 17 and the kit remains
   iOS 26.

## Tests

`OokoTests/PhotoStoreTests.swift` exercises save, generated thumbnail, metadata
reload, and deletion in a temporary directory.
