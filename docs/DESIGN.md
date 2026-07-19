# Ooko design

## Product model

Ooko v0.1 is one local SwiftUI app with three surfaces:

1. **Parent setup** — privacy and Guided Access instructions
2. **Kid home** — one dominant camera action and secondary gallery action
3. **Private gallery** — thumbnails, full-screen viewing, and deletion

There is no backend, account, sync engine, share sheet, or Photos-library
integration.

## Architecture

```text
OokoApp
└── RootView
    ├── ParentSetupView
    └── HomeView
        ├── OokoCameraView
        │   ├── CameraController (AVCaptureSession)
        │   └── CameraPreview (AVCaptureVideoPreviewLayer)
        └── GalleryView
            └── PhotoDetailView

PhotoStore
├── Application Support/OokoPhotos/*.jpg
├── Application Support/OokoPhotos/*-thumb.jpg
└── Application Support/OokoPhotos/photos.json
```

`PhotoStore` is the only owner of file paths and metadata. Views receive it as
an environment object.

## Storage

- Original: JPEG quality 0.90
- Thumbnail: center-cropped 360×360 JPEG quality 0.78
- Metadata: UUID, filenames, capture date
- Files excluded from backup
- File protection: complete until first user authentication
- Newest-first ordering

## Camera

Ooko owns the full camera chrome. Capture freezes the processed image over the
live preview inside a framed card at 80% of the screen size, saves immediately,
holds for one second, then slides the frame down off-screen. The session keeps
running so another photo can be taken immediately.

The lower-left thumbnail shows the latest private Ooko photo and opens the
in-app gallery. No Photos APIs are involved.

Simulator behavior is intentionally a clear unavailable-camera message. Real
capture must be tested on a physical iPhone.

## Guided Access

Kid-facing flows do not open external apps, sheets from other processes, or
system share UI. Navigation is entirely in-app and has large close/back actions.

## Deployment

Ooko targets iOS 17 so it can run on older practical hardware. The shared
`gsv-ios-kit` currently targets iOS 26, so Ooko stays dependency-free.
