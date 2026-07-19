# Ooko release notes

Newest first. Keep this in sync with
`Ooko/Resources/RELEASE-NOTES.md`.

## 2026.07.18.6 — 2026-07-18

- KidOS home grid with live Camera, Photos, and Draw
- Draw: PencilKit tool picker, undo, undoable trash, tear-away save into Photos
- Photos Trash (⋯ menu) with restore / delete forever and 30-day purge
- Camera polish: tap-to-focus, macro, hardware shutter, fly-to-thumbnail
- App stays portrait-locked except while using the camera

## 2026.07.18.5 — 2026-07-18

- First TestFlight candidate after App Store Connect setup (`com.gsv.ooko`)

## 2026.07.18.4 — 2026-07-18

- Fix XcodeGen resource inclusion so AppIcon and bundled release notes are present in device builds

## 2026.07.18.3 — 2026-07-18

- Replace the stock camera with Ooko’s custom AVFoundation camera
- Photos save automatically without a reading-dependent confirmation screen
- Captures freeze in an 80% framed card for one second, then slide down
- Latest-photo thumbnail opens Ooko’s private gallery
- Camera permission now happens during parent setup

## 2026.07.18.2 — 2026-07-18

- Add the first Ooko app icon

## 2026.07.18.1 — 2026-07-18

- Initial iOS 17 SwiftUI project generated with XcodeGen
- Parent setup explains privacy and Guided Access
- Native camera capture saves only inside Ooko
- Private gallery supports thumbnails, full-screen viewing, and deletion
- No network, analytics, accounts, or Photos-library permission
