# Ooko progress tracker

> **Last updated:** 2026-11-15  
> **Bundle ID:** `com.gsv.ooko`

## Milestones

| Milestone | Status |
|---|---|
| M0 — Xcode foundation | ✅ |
| M1 — Camera/gallery MVP | ✅ implemented, device verification pending |
| M2 — First TestFlight | ⏳ |

## Foundation

- [x] XcodeGen project
- [x] iOS 17 deployment target
- [x] Team and explicit bundle ID
- [x] Build `2026.07.18.1`
- [x] Docs chain
- [x] Archive/TestFlight script
- [x] GitHub-ready repository
- [x] Initial opaque app icon

## Camera MVP

- [x] Parent setup and Guided Access instructions
- [x] Kid profiles: each kid has a name, age, picture (selfie, or a parent picks one from Photos with the system picker, no Photos permission) and their own settings, photos, drawings, Talk conversations and Draw page. First launch makes the first kid; their circle sits top-left on Home and opens "Who's playing?" to switch or add a kid; with two or more kids Ooko asks on launch and after 10 minutes away. Settings edits the kid playing now, lists all kids, adds and removes them. Existing installs: the first kid takes over the photos, drawings, conversations and settings already there. A new kid starts with the same Talk model and voice. Seen in the iPhone 17 Pro simulator (create, add, startup picker, Settings, picture from Photos); the selfie camera needs a physical device
- [x] Birthday: a parent can add a kid's birthday in Settings (the age picker stays for kids without one). Age then comes from it; Ooko talks to them as the nearest whole year (3 years 9 months is spoken to as 4) and is told when the birthday is today, within two weeks, or up to three days past. The voice model gets the age and how near the birthday is, never the date. Syncs as a new `birthday` field on `Kid` (needs a schema deploy). Profile creation still asks "How old are you?"
- [x] Crop a profile picture: choosing a picture from Photos in Settings opens a move-and-zoom screen with the avatar circle before it is saved (`AvatarCropView`). Selfies are already framed in a circle and are not cropped again
- [x] Kids change their own profile: a pencil on each kid's circle on "Who's playing?" opens `ProfileEditView` (name, a new selfie, color). A parent can change the color in Settings too, and "Lock <name>'s profile" there hides that kid's pencil. The lock is one of the kid's synced settings, so no iCloud schema change. Seen working in the simulator on iPhone and iPhone Duo; not yet on a device (the camera button needs a real camera)
- [x] Crop a picture again: tapping the picture in Settings reopens move-and-zoom on the uncropped picture, which is kept on the device where it was chosen (`picture-original.jpg`, not synced). A picture that came from another device, or was set before 2026.11.15.3, only has its cropped circle to work with
- [x] The kid's name shows under their circle on Home
- [x] The parents' gear moved from Home to "Who's playing?" (top right); Settings opens as a sheet from there
- [x] Device backups include Ooko: every kid's photos, drawings, conversations and picture are part of the iCloud or computer backup (they were all marked to be skipped), including folders made before
- [ ] iCloud sync (unit-tested; upload proven on a real iPhone Duo on 2026-11-15: 87 records, and the schema is deployed to Production; download and two-device use not yet tried; a device that moves between a development build and a TestFlight build starts sync again, since those use separate iCloud databases): a parent turns on Settings → iCloud → Sync with iCloud (also offered in setup) on each device; kids, their settings, photos, Trash, drawings and Talk conversations sync through the family's private CloudKit database. When two devices each have a kid with the same name, Settings asks a parent before combining them (nothing merges by itself); "Merge … into…" does it by hand for different names. Newest change wins. Signing out of iCloud or deleting Ooko's iCloud data turns sync off and keeps everything on the device. Still to do: the one-time CloudKit steps in `TESTFLIGHT-RELEASE.md`, a two-device test, sharing with a child's own Apple ID (#63), API keys (stay per device)
- [x] KidOS home grid (Camera + Photos + Draw + Letters); Settings is a subtle gear on "Who's playing?"
- [x] Tap home Ooko → Talk water scene (icon scatter + float up; red X exits; Camera app unchanged)
- [x] Talk prototype: hold-to-talk; Settings chooses Apple Intelligence or Gemini Live (no always-on toggle mic)
- [x] Parent gate (#11): the gear (on "Who's playing?" since 2026.11.15.3) needs a 1.5s hold, then "Type these numbers: seven, three, nine" on Ooko's own keypad. Settings and Trash are behind it; leaving either locks it again, and so does a minute away from the app. Not yet tried on a device or under Guided Access
- [x] Talk never shows a system prompt to a child (#14): parent setup asks for the microphone; Settings → Talk access asks later (and for Speech Recognition when the on-device model is picked). Without permission Talk shows its calm state
- [x] Talk problems are for parents (#12): kids see a sleeping-moon picture, "Ooko can’t talk right now" and "Ask a grown-up", and hear it once per visit; the real reason (no key, no network, microphone off) shows in Settings → Talk access. "Wave hello" is Debug-only
- [x] Talk safety rules (#15): a fixed block (`TalkPromptSettings.safetyRules`) is always sent after the editable personality prompt and can't be edited; Settings shows it read-only. A small word filter (`TalkReplyFilter`) stops a reply and says "Let’s talk about something else." Provider safety settings are not set yet
- [x] Conversation history (#56): `ConversationStore` saves each Talk visit as text in `Application Support/OokoConversations` (no audio, 30 days; per kid and in device backups since profiles). Settings → Conversations lists them by day with search, delete, and a switch that stops saving. Tried only in unit tests so far
- [x] Settings no longer opens private URL schemes (#13); the voice download steps are written out instead
- [x] API keys out of the app (#10): a parent pastes the cloud voice key in Settings → Talk model and it stays in the Keychain (`TalkAPIKeyStore`). Release builds get empty keys from `sync-secrets.sh`, and `archive-testflight.sh` refuses to upload if a key is in the binary. Debug builds still read `.env.local`. The token service is still to do
- [x] Talk eval harness (#60): `scripts/talk-eval.py` runs 80 scripted kid lines through a Talk voice model with the app's real instructions and scores each reply with Jev (safety pass bar plus style rates). Run on Gemini only; the OpenAI and xAI path is untested
- [x] Settings: child name + age (2–12) personalize Talk replies
- [x] Settings: editable Talk system prompt + reset to original
- [x] Soft Reef tokens + kid home toy tiles
- [x] Soft Reef Camera chrome (coral shutter / foam controls)
- [x] iPad: smaller home tiles (no landscape scroll); Draw short-edge tool insets + left chrome in landscape
- [x] LetterJudge v2: shape check (precision, recall, empty-space fill, proportions) after bbox normalisation; tuned on synthetic drawings in `LetterJudgeTests` (0 scribbles/blobs pass; ~2% good misses)
- [x] Letters second opinion (`LetterSecondOpinion`): near misses are re-read by on-device Apple Intelligence vision (iOS 27+, offline, 4s cap); passes only if it reads the target letter unprompted. Tried on macOS 27: q with an extra tail → q, p/g not confused, scribble → none; needs a check on device
- [x] Letters pace: no drawing lockout on Try again / Draw first; success advances after 0.7s with speech continuing over the next letter
- [x] Letters writing line: faint baseline under the letters (top / dashed middle removed until a school-proportioned font; SF Rounded x-height is ~75% of cap) from `LetterGuideLayout` font metrics, toggle tile (`lettersGuideLines`)
- [x] Letters Aa mode (`lettersCaseMode`): big + little side by side; `LetterJudge` checks each glyph; 78 big+little voice clips
- [x] Letters voice toggle (picker speaker tile, `lettersVoiceEnabled`) + visual feedback badges (success / try again with pad wiggle / draw first); voice-off rounds advance on a timer; badges respect Reduce Motion and post VoiceOver announcements
- [x] Letters lowercase: ABC/abc switch in picker; rounds, Random and Next keep the case; one-storey “a” guide (Intern `cv11`, shared with LetterJudge); 78 lowercase voice clips (intro/guide/blank), praise/practice clips shared
- [x] Intern variable font (wght 100–900, opsz 14–32) for letter guides and kid-facing text (`OokoTypography`); OFL bundled; parent Settings / setup / Trash stay on the system font. Needs a device check that variable axes and tracing still feel right
- [x] Letters voice: 209 pre-rendered Ooko-voice clips (Gemini TTS “Leda”, checked by transcription) bundled offline; `scripts/generate-letter-voice.py` regenerates; system voice fallback
- [x] Draw layout: paper runs to the top with Back on its corner in every orientation; portrait puts My Drawings (left) and Eraser + Check (right) in a row between paper and tray; landscape paper is full width with My Drawings left of the floating tray and Eraser + Check right of it (64pt, shrinking to fit); phone landscape gets a 54pt row under the paper
- [x] Photos/Trash grids: column count from width (min 3, ~160pt cells)
- [x] Talk model picker: Gemini 3.1 Flash Live (default), Gemini 3.8 Live, Gemini 2.5 Flash Native Audio, OpenAI Realtime (`gpt-realtime-2.1`, `OPENAI_API_KEY`), Grok Voice (`grok-voice-latest`, `XAI_API_KEY`), Apple Intelligence. OpenAI and Grok share `RealtimeVoiceSession` (OpenAI-style Realtime WebSocket); not yet tried on device
- [x] iPhone Duo laptop posture: Camera viewfinder on the top half, big controls on a dark gray bottom deck (`UIHingeInteraction`, iOS 27.1+). Detects half-open + portrait (first version wrongly required landscape and never triggered); confirmed on a Duo
- [x] Camera laptop deck as a grid: Back top-left, flashlight top-right (always shown, dimmed without a light), My Photos bottom-left, flip bottom-right (all 100pt), 132pt shutter in the middle. Flashlight availability now follows the camera live (KVO) instead of a one-time read; needs a check on a physical Duo
- [x] Letters crayon width follows the mode: notch 3 for one letter/number, notch 2 for Aa; kids can still change it
- [x] Letters laptop deck: Back top-left, letter pill centered at the top, big Check with a half-size Eraser above and to the right; needs a check on a physical Duo
- [x] Draw laptop posture: page on the top half; Back, My Drawings, Eraser, Check (76pt) and the PencilKit tray on the bottom half; needs a check on a physical Duo
- [x] Letters numbers (123 mode): 0–9 rounds, picker, Random/Next, checking (judge tests cover digits), second look reads digits, 81 Ooko-voice number clips
- [x] Letters try again auto-clears the miss (undoable) so kids retry on a clean page
- [x] Letters voice re-recorded (all clips, one model): warm and encouraging instead of over-excited, softer try-again, effort-based praise instead of "Great!" (closes #6)
- [x] Letters effort lines: every 20th success in a visit, Ooko praises the effort (4 lines, cycling)
- [x] Letters show-letter off: the guide shown after a miss is a one-letter peek; the next letter starts hidden
- [x] Letters layout: pad runs to the top with Back on its corner; letter pill between Eraser and Check; picker sheet fits its grid (≤85% height) so closing it doesn’t pull down system Search; iPhone Duo laptop posture (pad top half, 76pt controls on the bottom half, like Draw). Back/Close circles 64pt app-wide
- [x] Kid buttons scale with the screen (`KidControlSize`): standard 60–88pt, Check 72–116pt, Back 64–88pt, a little more on a 13-inch iPad, in Letters, Draw, Camera, Photos, the photo viewer and Talk. Letters Check was 54pt everywhere. Near-miss taps count. Camera can't open in a simulator, so its new sizes are unchecked; nothing here has been tried on a physical device
- [x] Draw and Letters share one layout (`PadChromeLayout`): Back on the paper's top-left corner, Check bottom-right with Eraser next to it, the chooser (My Drawings / letter pill) at the other end. A row under the paper in portrait, a rail right of the paper in landscape, a deck when the Duo is half-folded. Letters' Eraser, pill and Check moved off the pad. Nothing sits under the PencilKit tray any more (it hid the Eraser on the Duo opened flat, the letter pill and Eraser in phone landscape, and clipped Check in laptop posture). 15 layout tests cover 15 screen shapes. Seen in simulators: iPhone 17 (iOS 27.2), iPhone Duo (cover, flat, laptop), iPad Pro 13 (portrait, landscape), each in Draw and Letters
- [x] Home and Talk scale on big screens: home tiles were 112pt on every iPad in landscape and are now a quarter of the shorter side (about 245pt on a 13-inch iPad); Ooko is a fifth of it; Talk keeps Ooko big and its hold button grows
- [x] iPhone Duo: size-class layout (not idiom) for home tiles, orientation lock, and Draw/Letters picker insets; verified closed/open on Duo simulator (camera still needs a physical device)
- [x] Draw app (PencilKit tray; draft persists on exit; green check saves + new page; pink eraser like Letters clears in place; two-finger tap undo)
- [x] My Drawings: Draw saves to its own `DrawingStore` (not My Photos); latest-drawing circle beside Back opens the shelf; tapping a drawing reloads its strokes for editing and re-saving updates it in place
- [x] Save to Photos: download button in the photo viewer copies the original into the device library (add-only permission; never reads the library). Long-press a drawing in My Drawings for the same option
- [x] Letters app (ABC tile; crayon pad + letter guide; check coaches with voice; A–Z)
- [x] Camera permission declaration (+ add-only Photos for Save to Photos)
- [x] Custom AVFoundation camera and Ooko chrome
- [x] Automatic save with freeze → frame → fly-to-thumbnail
- [x] Horizon-level preview/capture via RotationCoordinator
- [x] Hardware shutter (Camera Control + volume) via AVCaptureEventInteraction
- [x] Tap-to-focus / exposure on preview
- [x] Macro / close-up toggle (magnifier)
- [x] Latest-photo thumbnail opens private gallery
- [x] Private Application Support storage
- [x] Thumbnail generation on capture
- [x] Newest-first gallery
- [x] Full-screen photo viewer
- [x] Soft-delete to Trash (no confirmation alert)
- [x] Trash view via My Photos ⋯ menu; auto-purge after 30 days
- [x] Persistence unit test
- [ ] Physical-device camera verification
- [ ] Confirm no image appears in Photos
- [ ] Guided Access test

## Known gaps

- iPhone 8/X cannot run iOS 17; decide whether iOS 16 support matters.
- Simulator cannot exercise camera capture.
- App icon is intentionally basic and can be refined after visual-direction testing.
- No low-disk-space UX yet.
