## Project: Ooko

Private, locked kid camera with a friendly octopus companion.

## Key documents

- `docs/CODEBASE-TOUR.md` — architecture, data flow, and traps
- `docs/DESIGN.md` — product surfaces and technical design
- `docs/DESIGN_LANGUAGE.md` — visual and interaction contract
- `docs/PRD.md` — v0.1 product requirements
- `docs/ROADMAP.md` — sequenced milestones
- `docs/STRATEGY.md` — implementation strategy
- `docs/PRD-PROGRESS.md` — living checklist
- `docs/TESTFLIGHT-RELEASE.md` — archive/upload process
- `docs/RELEASE-NOTES.md` — tester-facing release history

When the UI disagrees with `DESIGN_LANGUAGE.md`, the doc wins. When the doc
disagrees with reality, update the doc.

## Stack

- SwiftUI + minimal UIKit camera interop
- iOS 26+ (matches gsv-ios-kit for GSVAbout)
- XcodeGen (`project.yml` is the project source of truth)
- Local FileManager storage only
- No backend, accounts, analytics, or Photos library access
- Photos stay sandbox-only; Talk may use on-device Apple Intelligence (and later
  optional Private Cloud Compute) — not a general networking stack
- Bundle ID: `com.gsv.ooko`
- Team: `WZRRA4NFBY`

Links `GSVAbout` from `gsv-ios-kit` (exact tag in `project.yml`) for Settings
build / release notes. Do not add `GSVChatUI` unless product needs it.

## Load-bearing invariants

1. Captured photos stay inside Ooko. Never call `PHPhotoLibrary` or request a
   Photos permission in v0.1.
2. Ooko remains fully usable under Guided Access; do not depend on system
   navigation, sharing, multitasking, or external URLs for the kid flow.
3. The primary flow uses large targets, minimal words, and forgiving actions.
4. `PhotoStore` owns all image files, thumbnails, metadata, and deletion.
5. Photos and core kid apps stay offline. Talk may download speech assets once
   and may later use Private Cloud Compute; do not add analytics or general
   networking without an explicit PRD change.

## Project structure

```text
ooko/
├── Ooko/App
├── Ooko/Design
├── Ooko/Features
├── Ooko/Models
├── Ooko/Services
├── Ooko/Resources
├── OokoTests
├── docs
└── scripts
```

## Concurrency protocol

1. One primary session owns build bumps, releases, and narrative docs.
2. Other sessions use worktrees and `cursor/<topic>` branches.
3. Never `git add -A`; stage explicit paths.
4. Do not merge or push `main` without James’s clearance.

## Build and test

```bash
xcodegen generate
xcodebuild \
  -project Ooko.xcodeproj \
  -scheme Ooko \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  test
```

Camera capture must be verified on a physical iPhone.

## Releases

- Marketing version starts at `1.0`.
- Build numbers use `YYYY.MM.DD.N`.
- Update `Ooko/Resources/RELEASE-NOTES.md` and `docs/RELEASE-NOTES.md`.
- `bash scripts/archive-testflight.sh --confirm` requires explicit approval and
  an existing Apple Developer/App Store Connect record.

## Ship gate

Current gate: James can open the generated Xcode project, run the UI in
Simulator, test camera capture on device, and create the App Store Connect app.

## Progress

Update `docs/PRD-PROGRESS.md` whenever features land.
