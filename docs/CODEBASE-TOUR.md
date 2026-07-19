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
`HomeView` is the KidOS app grid. `DrawView` wraps PencilKit (`PKCanvasView` +
`PKToolPicker`) and can save into `PhotoStore`. Camera:
`OokoCameraView`; `CameraController` owns the capture session,
photo output, and `RotationCoordinator` while `CameraPreview` renders the live
preview and registers `AVCaptureEventInteraction` for hardware shutter.

Each capture saves immediately through `PhotoStore`, freezes the full frame,
shrinks into a white-framed card, then flies into the lower-left thumbnail.
The camera thumbnail opens the private `GalleryView`.

`GalleryView` reads metadata and generated thumbnails. Delete moves photos into
Trash (`trash.json`) for 30 days; `TrashView` is reached from the My Photos ⋯
menu. `PhotoDetailView` loads the original on demand and soft-deletes (or
restores / purges from Trash) through `PhotoStore`.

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
