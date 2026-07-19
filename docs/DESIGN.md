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
        ├── CameraPicker (UIImagePickerController)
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

`UIImagePickerController` provides the native capture, Retake, and Use Photo
flow. It returns the image to Ooko but does not write it to Photos.

Simulator behavior is intentionally a clear unavailable-camera message. Real
capture must be tested on a physical iPhone.

## Guided Access

Kid-facing flows do not open external apps, sheets from other processes, or
system share UI. Navigation is entirely in-app and has large close/back actions.

## Deployment

Ooko targets iOS 17 so it can run on older practical hardware. The shared
`gsv-ios-kit` currently targets iOS 26, so Ooko stays dependency-free.
