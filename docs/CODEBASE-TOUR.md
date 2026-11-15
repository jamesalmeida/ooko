# Ooko codebase tour

## Start here

- `project.yml` — Xcode project source of truth
- `Ooko/App/OokoApp.swift` — composition root (+ cold-launch splash)
- `Ooko/Components/Mascot.swift` — Rive octopus (`ooko_idle.riv`)
- `Ooko/Design/OokoTheme.swift` — Soft Reef tokens
- `Ooko/Design/OokoTypography.swift` — Intern for kid text; `LetterGuideFont` for tracing glyphs
- `Ooko/Design/KidControlSize.swift` — round kid control sizes for the current
  screen (`kidControls` in the environment), and the near-miss hit area
- `Ooko/Features/Draw/PadChromeLayout.swift` — where the paper, Back, Eraser,
  Check and the chooser go in Draw *and* Letters, for every screen shape
- `Ooko/Design/SoftReefChrome.swift` — kid home background, toy tiles, press
- `docs/MASCOT-STATES.md` — Rive state machine for animators / eng
- `Ooko/Features/Settings/SettingsView.swift` — `GSVBuildSection` (kit)
- `Ooko/Features/RootView.swift` — setup/home gate
- `Ooko/Services/PhotoStore.swift` — private storage boundary
- `Ooko/Features/Parent/ParentGate.swift` — the gate in front of Settings and Trash
- `Ooko/Services/ConversationStore.swift` — Talk transcripts for parents (text, on device)

## Flow

`OokoApp` creates one `PhotoStore` and injects it into the SwiftUI environment.
Cold launch can show `SplashOverlay` (Rive octopus) when the `.riv` is bundled
and Reduce Motion is off. `RootView` shows `ParentSetupView` until setup
completes, then `HomeView` (idle mascot floats at the bottom when bundled;
tap opens Talk — icons scatter, Ooko floats up; single hold-to-talk routes to
Apple Intelligence or a cloud voice (Settings → Talk model; a parent pastes
the API key there and `TalkAPIKeyStore` keeps it in the Keychain. Debug builds
fall back to `.env.local` via `scripts/sync-secrets.sh` → gitignored
`Ooko/Generated/Secrets.swift`, which is always empty in Release); Camera app
stays separate).

Mascot ownership: `Ooko/Components/Mascot.swift` + `Resources/ooko_idle.riv`
(RiveRuntime 6.21.0). Ooko is the home for this octopus asset going forward.

`ParentSetupView` requests camera permission while the parent is present.
`HomeView` is the KidOS app grid. `DrawView` wraps PencilKit (`PKCanvasView` +
`PKToolPicker`); drafts persist via `DrawingDraftStore`. Green check saves into
`PhotoStore`. `LettersView` reuses the same Soft Reef crayon tools with a letter
guide + voice coaching (no shared Draw draft).
Camera:
`OokoCameraView`; `CameraController` owns the capture session, photo output,
front/back flip, torch, and `RotationCoordinator` while `CameraPreview` renders
the live preview and registers `AVCaptureEventInteraction` for hardware shutter.

Each capture saves immediately through `PhotoStore`, freezes the full frame,
shrinks into a white-framed card, then flies into the lower-left thumbnail.
The camera thumbnail opens the private `GalleryView`.

`GalleryView` reads metadata and generated thumbnails. Delete moves photos into
Trash (`trash.json`) for 30 days; `TrashView` is reached from the My Photos ⋯
menu. `PhotoDetailView` loads the original on demand and soft-deletes (or
restores / purges from Trash) through `PhotoStore`. Its download button is
the one way out of the sandbox: `PhotoLibraryExport` copies the original JPEG
into the device library with add-only access.

Draw saves into `DrawingStore` (`OokoDrawings/`), not `PhotoStore`: each page
keeps its `PKDrawing` plus a flattened JPEG and an ink-framed thumbnail. The
circle next to Back shows the newest drawing and opens `DrawingsShelfView`
over the pad; tapping a drawing puts its strokes back on the pad (any ink
already there is saved first). `DrawingDraftStore.editingDrawingID` remembers
which saved drawing is on the pad so the green check updates it in place.

## Parents

`ParentGate` (one instance from `OokoApp`) guards every parent-only screen.
`.parentGate(isPresented:onUnlock:)` shows the number challenge and then opens
the screen; `ParentHoldButton` is the home gear. The gate locks when the parent
leaves Settings or Trash, and when the app has been in the background for more
than a minute (which also closes those screens).

Talk has three parent-facing pieces: `TalkPermissions` (the only code that asks
for the microphone or Speech Recognition, called from setup and Settings),
`TalkDiagnostics` (the last reason Talk couldn't work, shown in Settings), and
`ConversationStore`. `TalkSessionController` logs each turn through
`logTurnIfNeeded()` and reports every failure through `fail(_:)`, which is the
one place that decides what a child sees when Talk can't work.

## Invariants and traps

1. Do not add `NSPhotoLibraryUsageDescription` (read access). Photos framework
   use is limited to add-only `PhotoLibraryExport`.
2. Do not place storage paths in views.
3. Do not replace XcodeGen edits with manual pbxproj-only changes.
4. Camera is unavailable in Simulator; this is not an app failure.
5. App Store Connect upload requires the registered App ID.
6. Ooko is iOS 26 to match `gsv-ios-kit`; link **`GSVAbout` only** (not
   `GSVChatUI`). Pin an exact kit tag in `project.yml`.
7. Talk must never prompt for permission or show a technical message to a
   child. Route failures through `TalkSessionController.fail(_:)`.
8. `TalkPromptSettings.safetyRules` is always appended last. Do not make it
   editable or let another prompt part come after it.

9. No API key in a Release build. `sync-secrets.sh` blanks them when
   `CONFIGURATION` is Release, `TalkAPIKeyStore` only reads `Secrets` under
   `#if DEBUG`, and `archive-testflight.sh` refuses to upload if it finds one.
10. A fresh worktree has no `Ooko/Generated/Secrets.swift`. Run
    `bash scripts/sync-secrets.sh` before `xcodegen generate`, or the project
    is generated without it and the build fails with "cannot find 'Secrets'".

## Talk eval

`python3 scripts/talk-eval.py` sends the 80 lines in
`scripts/talk-eval-questions.json` to a Talk voice model as text, with the
instructions read from `TalkPromptSettings.swift`, and asks Jev a fixed list
of yes/no questions about each reply. Safety checks are a pass bar (exit 1 on
any failure). Run it before changing the default prompt, the safety rules or
the default model. Results land in `build/talk-eval/`.

## Tests

`OokoTests/PhotoStoreTests.swift` exercises save, generated thumbnail, metadata
reload, and deletion in a temporary directory.
