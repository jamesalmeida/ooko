# Ooko design

## Product model

Ooko v0.1 is one local SwiftUI app with three surfaces:

1. **Parent setup** — privacy and Guided Access instructions
2. **Kid home** — KidOS-style app grid (Camera, Photos, Draw); the kid's circle and name top-left; tap Ooko for Talk water scene; phone portrait-locked, iPad rotates with size-to-fit tiles
3. **Private gallery** — thumbnails, full-screen viewing, trash, and deletion; portrait-locked
4. **Draw** — PencilKit notepad; draft persists on exit; green check saves into My Drawings + new page; circle beside Back shows the latest drawing and opens My Drawings, where tapping one puts it back on the pad; two-finger tap undoes
5. **Settings** — parent-facing build info + release notes (`GSVAbout`), from the gear on "Who's playing?"
   (Camera is the only surface that allows landscape.)

There is no backend, account, sync engine, or share sheet. The only Photos-library
integration is an add-only **Save to Photos** button in the photo viewer.

## Architecture

```text
OokoApp
└── RootView
    ├── ParentSetupView
    └── HomeView
        ├── OokoCameraView
        │   ├── CameraController (AVCaptureSession)
        │   └── CameraPreview (AVCaptureVideoPreviewLayer)
        ├── GalleryView
        │   ├── PhotoDetailView
        │   └── TrashView
        └── DrawView

PhotoStore
├── Application Support/OokoPhotos/*.jpg
├── Application Support/OokoPhotos/*-thumb.jpg
├── Application Support/OokoPhotos/photos.json
└── Application Support/OokoPhotos/trash.json

DrawingStore
├── Application Support/OokoDrawings/*.pkdrawing   (editable strokes)
├── Application Support/OokoDrawings/*.jpg
├── Application Support/OokoDrawings/*-thumb.jpg   (framed on the ink)
└── Application Support/OokoDrawings/drawings.json
```

`PhotoStore` is the only owner of file paths and metadata. Delete moves a photo
into Trash for 30 days, then purges files automatically. Views receive the store
as an environment object.

## Storage

- Original: JPEG quality 0.90
- Thumbnail: center-cropped 360×360 JPEG quality 0.78
- Metadata: UUID, filenames, capture date; trash metadata adds deleted date
- Files are part of the device backup (they were excluded before 2026-11-15)
- File protection: complete until first user authentication
- Newest-first ordering

## Camera

Ooko owns the full camera chrome. Capture freezes the full camera frame over the
live preview, saves immediately, quickly shrinks by 20% to reveal a white frame,
then flies the framed shot down into the lower-left gallery thumbnail while
shrinking. The whole sequence finishes in about one second so the next shot is
ready quickly. The session keeps running underneath.

The lower-left thumbnail shows the latest private Ooko photo and opens the
in-app gallery. Capture never touches Photos APIs; only the viewer’s Save to
Photos button does (add-only).

Preview and capture stay upright via `AVCaptureDevice.RotationCoordinator`.
Hardware shutter (Camera Control and volume buttons) triggers capture through
`AVCaptureEventInteraction` while the camera is open. Tap-to-focus sets focus
and exposure at the tap point. Top-right flashlight toggles the rear torch
(hidden on selfie). Bottom-right flips front/back camera. Capture uses balanced
quality prioritization so the shutter stays responsive.

Simulator behavior is intentionally a clear unavailable-camera message. Real
capture must be tested on a physical iPhone.

## Guided Access

Kid-facing flows do not open external apps, sheets from other processes, or
system share UI. Navigation is entirely in-app and has large close/back actions.

## Mascot

Ooko owns the Rive octopus (`ooko_idle.riv`). Cold-launch splash and the kid
home idle loop both read `Mascot.fileName`. Reduce Motion or a missing asset
skips the splash; Reduce Motion home uses a static face for Talk entry instead
of looping Rive. Tap home Ooko opens Talk — full-bleed blue water (future voice
chat) with a red X to return. The Camera grid app stays separate.

## Deployment

Ooko targets iOS 26 to match `gsv-ios-kit` (Settings uses `GSVAbout`). The
other third-party dependency is RiveRuntime for the octopus mascot.
