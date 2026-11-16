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
- No backend, accounts of Ooko's own, analytics, or Photos library access
- Optional iCloud sync (off until a parent turns it on): CloudKit private
  database in the family's own iCloud, container `iCloud.com.gsv.ooko`
- Photos stay sandbox-only; Talk may use on-device Apple Intelligence or a
  parent-chosen cloud voice model (Gemini Live, OpenAI Realtime, Grok Voice).
  A parent pastes the API key in Settings and it stays in the Keychain
  (`TalkAPIKeyStore`); only Debug builds may read `.env.local` via
  `scripts/sync-secrets.sh`, and Release builds never contain a key — not a
  general networking stack
- Bundle ID: `com.gsv.ooko`
- Team: `WZRRA4NFBY`

Links `GSVAbout` from `gsv-ios-kit` (exact tag in `project.yml`) for Settings
build / release notes. Do not add `GSVChatUI` unless product needs it.

## Load-bearing invariants

1. Captured photos and drawings stay inside Ooko unless someone taps **Save to
   Photos** (photo viewer, or long-press in My Drawings). `PhotoLibraryExport`
   is the only `PHPhotoLibrary` call: add-only access,
   never read the library, never request full Photos permission. The one way
   in is a kid's profile picture: in parent Settings, the system
   `PhotosPicker` hands Ooko only the picture the parent chooses, with no
   Photos permission.
2. Ooko remains fully usable under Guided Access; do not depend on system
   navigation, sharing, multitasking, or external URLs for the kid flow.
3. The primary flow uses large targets, minimal words, and forgiving actions.
4. `PhotoStore` owns all photo files, thumbnails, metadata, and deletion
   (`DrawingStore` owns drawings; `ProfileStore` owns kids' profile pictures).
   Each kid's photos, drawings and conversations live in their own folder
   under `OokoProfiles/<id>/`.
5. Photos and core kid apps work offline. Talk may download speech assets once
   and may stream to the cloud voice model a parent picks in Settings. With
   iCloud sync turned on by a parent, kids, settings, photos, drawings and
   conversations go to the family's private iCloud database through
   `CloudSync` and nowhere else; with it off, nothing leaves the device. Do
   not add analytics or general networking without an explicit PRD change.
6. Sync never deletes what it cannot account for: signing out of iCloud or
   deleting Ooko's iCloud data turns sync off and keeps everything on the
   device. A kid folded into another leaves a signpost record; never delete
   that record.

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

1. Every agent session — the primary one included — works in its own git
   worktree on its own branch. Keep the main checkout (`~/dev/ooko`, on
   `main`) clean and use it only for merging, so a finished branch never
   waits on another agent's uncommitted edits.
2. Branches are named with a short kebab-case description only (e.g.
   `letters-layout`). No `cursor/`, `claude/`, or other tool prefixes.
3. One primary session owns build bumps, releases, and narrative docs.
4. Never `git add -A`; stage explicit paths.
5. Do not merge or push `main` without James’s clearance.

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

## Progress

Update `docs/PRD-PROGRESS.md` whenever features land.
