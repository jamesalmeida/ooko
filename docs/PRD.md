# Ooko PRD

**Private, Locked Kid Device with Friendly Octopus Companion**  
**v0.1 Scope:** Camera-only MVP  
**Date:** July 18, 2026  
**Owner:** James Almeida

## Vision

Ooko turns an old iPhone into a dedicated, safe, delightful device for young
children. Guided Access locks the phone into a curated experience led by a calm,
friendly octopus companion.

The long-term product may include creative tools, drawing, safe voice AI,
stories, and parent controls. Version 0.1 intentionally ships only a private
camera and gallery.

## Problem

Parents want positive screen time without handing children the entire phone.
Dedicated kid tablets cost more, while shared-device photos pollute the parent’s
camera roll. Ooko repurposes existing hardware into one focused creative tool.

## Users

- Children approximately ages 3–7
- Parents who perform setup and enable Guided Access
- Future: grandparents, caregivers, and classrooms

Kids need large targets, immediate feedback, and minimal navigation. Parents
need privacy, confidence, and almost no recurring setup.

## v0.1 scope

### In scope

- Friendly home screen with one primary “Take a Photo” action
- Custom full-screen Ooko camera
- Capture automatically saves; the frozen frame flies into the gallery thumbnail
- Last-photo thumbnail opens Ooko’s private gallery
- Images stored exclusively in Ooko’s private app sandbox
- In-app gallery ordered newest first
- Full-screen photo viewing
- In-app deletion
- Persistence across launches
- Guided Access compatibility
- Camera permission only
- No network, accounts, analytics, or cloud sync (v0.1; optional iCloud sync shipped later, off by default: see `PRD-PROGRESS.md`)
- Large, kid-appropriate controls and minimal text

### Out of scope

- Drawing and notes
- AI or voice features
- Parent dashboard (kid profiles shipped later: see `PRD-PROGRESS.md`)
- Themes and customization
- Social sharing or export
- Photos-library access (beyond the add-only Save to Photos button)
- Android
- App Store marketing polish

## Success criteria

A parent can install Ooko, enable Guided Access, hand the phone to a child, and
the child can independently capture and review photos. Photos only appear in
the system camera roll when someone taps Save to Photos, no data leaves the device, and the child cannot exit
without the parent’s Guided Access passcode.

## Primary flow

1. Open Ooko under Guided Access.
2. Tap **Take a Photo**.
3. Capture; the frame freezes, saves, and flies into the gallery thumbnail.
4. Live camera is ready for another photo within about one second.
5. Open **My Photos**.
6. Tap a thumbnail to view it full screen.
7. Close or delete the photo.

## Parent setup

First launch explains:

- Ooko stores photos privately.
- Camera permission is required.
- Guided Access is enabled in Settings → Accessibility → Guided Access.
- Triple-clicking the side button starts Guided Access while Ooko is open.

No account is created.

## Technical requirements

- Native SwiftUI with an AVFoundation capture session and preview layer
- iOS 17+
- FileManager storage in Application Support
- JPEG originals plus generated thumbnails
- Lightweight Codable metadata
- `NSCameraUsageDescription`; `NSPhotoLibraryAddUsageDescription` (add-only) for Save to Photos; never read access
- Responsive on older practical iOS 17 hardware (iPhone XS/XR generation)
- Fully functional under Guided Access
- Zero network calls

The original PRD mentioned iPhone 8/X-era hardware, but those devices cannot run
iOS 17. Supporting them would require lowering the deployment target to iOS 16.

## UX principles

- Visual first, text second
- Targets at least 44pt and usually much larger
- Immediate feedback after capture/save
- Calm, warm, high-contrast palette
- Forgiving retake and delete flows
- No dead ends
- VoiceOver labels on interactive controls

## Risks

| Risk | Mitigation |
|---|---|
| Camera permission denied | Parent-friendly explanation and graceful fallback |
| Accidental camera-roll writes | Only the viewer’s Save to Photos button writes, add-only; capture and Draw never do |
| Slow gallery on old hardware | Generate 360px thumbnails when saving |
| Guided Access confusion | Put concise setup steps on first launch |
| Scope creep | Hold drawing, AI, sharing, and dashboards for later milestones |
| Kids-category review friction | Keep privacy model and data behavior explicit |

## Open product decisions

1. Final age range and reading level
2. Whether any parent settings belong in 0.1
3. Delete language and confirmation tone
4. How expressive Ooko should become in the first release
5. Whether iOS 16 support is worth adding for iPhone 8/X

## Roadmap

- v0.1 — private camera and gallery
- v0.2 — finger drawing / doodling
- v0.3 — heavily guarded voice stories and Q&A
- v0.4 — parent companion experience
- Later — themes, games, offline stories, multiple children, Android
