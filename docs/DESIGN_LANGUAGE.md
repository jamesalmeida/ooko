# Ooko design language

**Soft Reef** is the MVP visual / interaction guideline until a later revision.
The illustrated source of truth for humans is the Soft Reef HTML doc; this file
is the agent- and eng-facing digest. When they disagree, update both.

## Modes

| Mode | Feel | Notes |
|------|------|--------|
| **Kid** | Soft Reef — toy-like depth, bright activity color, calm motion | Guided Access; no share / external URLs |
| **Parent** | Familiar iOS liquid glass / native materials | Setup, Settings, Trash, future parent alerts |

## North star

If Ooko were a soft animated toy, the interface around him should feel like it
belongs in the same world.

## Hard rules

1. At most **one** UI Ooko at a time (partial counts). Zero is OK.
2. Activity icons never contain Ooko (face, tentacles, silhouette).
3. Ooko is the only UI character — no extra critters on controls.
4. Kid controls look pressable and give immediate feedback.
5. Meaning never depends only on color, animation, sound, or expression.
6. **No home placeholders** — an app joins the grid only when real.
7. Kid mode does not expose system share, external destinations, or parent-only
   destroy flows as playful toys.

See `docs/MASCOT-STATES.md` for Rive state prep.

## Tokens (one source of truth)

Soft Reef **overwrites** earlier placeholder theme values. Canonical names live
in `Ooko/Design/OokoTheme.swift` (`pool`, `foam`, `reefInk`, `ookoPurple`,
`coral`, `aqua`, `sun`, `kelp`, `danger`, … plus `*Deep` lips, home sky, layout,
and motion). Shared chrome: `Ooko/Design/SoftReefChrome.swift`
(`SoftReefHomeBackground`, `SoftReefToyTile`, `SoftReefToyCircle`,
`SoftReefShutter`, `SoftReefPressStyle`).

Legacy aliases (`ink`, `ocean`, `sand`, …) remain temporarily for unmigrated
call sites. Do not invent one-off hexes in views. Keep the Soft Reef HTML
swatch table and `OokoTheme` in lockstep.

Home activity mapping (MVP): Camera → Coral, Photos → Foam + Aqua icon,
Draw → wood-palette tan (`paletteWood`) + dark brown brush (`paletteInk`;
temp `paintbrush.pointed.fill`), Letters → Sun + **ABC** mark. Settings is a
subtle gear on "Who's playing?" (not a grid app, and not on Home).

## Palette (Soft Reef)

| Token | Hex | Use |
|-------|-----|-----|
| Pool | `#DDF4FF` | Kid backgrounds |
| Foam | `#FFFDF7` | Cards / neutral surfaces |
| Reef Ink | `#17324D` | Primary text |
| Ooko Purple | `#9A65D6` | Brand / Ooko-owned moments |
| Deep Purple | `#7445B0` | Purple depth / white-text purple |
| Coral | `#FF786F` | Camera / primary creation |
| Aqua | `#49C8D0` | Photos / collection |
| Palette Wood | `#E4C496` | Draw home tile (paint-palette tan) |
| Palette Wood Deep | `#C49A68` | Draw tile lip |
| Palette Ink | `#4A2E1A` | Draw brush on wood |
| Sun | `#FFC857` | Letters / celebration |
| Kelp | `#55BE73` | Save / success |
| Kelp Deep | `#379855` | Save button lip |
| Eraser Pink | `#FF9EB5` | Letters + Draw clear / start-over |
| Eraser Pink Deep | `#E06F8C` | Eraser button lip |
| Danger | `#B93848` | Destructive (parent purge) |
| Danger Deep | `#8E2836` | Destructive button lip |

Activity colors stay stable for that activity’s card and key controls. Purple
is not the default fill for every button.

## Type & layout

- Kid-facing: Intern (a rounded variable Inter — weight 100–900, optical size 14–32) via `OokoTypography`. Short verb-first copy. No italic. Text that is not a tracing glyph scales with Dynamic Type. Characters Intern does not cover (CJK, emoji, other scripts) fall back to the system font.
- Parent: standard SF Pro + liquid glass / Form patterns (setup, Settings, Trash).
- Kid targets ≥ 60pt; screen margin ~20pt.
- Round kid controls scale with the screen (`KidControlSize`, read from the
  environment as `kidControls`; the app root measures the window). From the
  screen's shorter side: standard controls (Eraser, My Drawings, flashlight,
  More) are 16% of it, 60–88pt; the one main action (Check) is 20%, 72–116pt;
  Back / Close is the standard size but never under 64pt. Past 800pt they keep
  growing slowly (100 / 132 on a 13-inch iPad). That gives 60 / 75 on a 375pt
  phone, 64 / 80 on a 402pt phone, and 88 / 116 on an 11-inch iPad and the
  iPhone Duo's inner display. Never hard-code a diameter for a kid control.
- Round kid controls take touches up to 6–10pt outside the circle
  (`kidHitSlop`), so a near miss on Check does not leave a dot on the page.
- Home scales with the screen too. Phones: tiles fitted to the width, up to
  168pt, with a 148pt Ooko. Big screens (regular width and height): tiles are a
  quarter of the shorter side (never under 168pt, so the iPhone Duo's inner
  display keeps phone-sized tiles; about 245pt on a 13-inch iPad), Ooko is a
  fifth of it (120–260pt), and the grid is centered in the space above him.
  Tiles are always fitted to the height as well, so nothing scrolls.
- Talk on big screens: Ooko keeps his home size instead of shrinking to a
  perch, the hold-to-talk button is 1.2× Check (96pt on a phone, about 140pt on
  iPad), and captions are 24pt.
- Phone: portrait for home / photos / setup; Camera, Draw and Letters may rotate.
- iPad: all orientations.
- iPhone Duo: cover display follows phone rules; inner display (regular/regular)
  rotates freely. Branch on size classes, never on device idiom alone.
- **Draw and Letters share one layout** (`PadChromeLayout`), so a child finds
  every control in the same place in both apps:
  - Back sits on the paper's top-left corner.
  - Check is in the bottom-right corner and is the biggest button.
  - Eraser is right next to Check.
  - The app's own chooser is at the other end of the same line: My Drawings in
    Draw, the letter pill in Letters (it opens the letter picker).

  The line of controls turns with the screen, so the paper keeps the long side:
  - Taller than wide (`row`): a row between the paper and the tray. Chooser on
    the left, Eraser then Check on the right.
  - Wider than tall (`rail`): a column right of the paper, at least 132pt wide
    (150pt on big screens) in both apps. Chooser at the top, Eraser above Check
    at the bottom. The tray floats under the paper.
  - iPhone Duo half-folded (`deck`): see laptop posture below.

  Nothing goes on the paper except Back, and nothing ever goes where the
  PencilKit tray may be. The tray floats centered on the *screen* (not the safe
  area) in every orientation, and its width changes with the device and iOS
  version: about 390pt on a phone, 610pt on the Duo's inner display, up to
  750pt on iPad. Its top edge is about 120pt above the screen's bottom on phones
  and the Duo, up to 140pt on iPad; `PencilCanvasController` holds the figures
  (`trayInset`, `trayWidth`). It no longer docks on a phone's trailing edge in
  landscape, and a child can shrink it to a bubble in the bottom-left corner.
  On a phone in landscape the rail stays inside the side safe area (the camera
  housing may be on either side); on big screens it may use the empty strip
  where the status bar would be.
- Letters: Back is the only button on the pad. It takes the screen's size but
  never covers a guide letter of the current mode
  (`LetterGuideLayout.clearTopLeadingSide`) and never goes under 64pt. The
  picker sheet is only as tall as its grid (at most 85% of the screen) so its
  grab handle never sits at the top edge, where pulling it down opens system
  Search; tapping above the sheet also closes it.
- iPhone Duo laptop posture (hinge partly open, inner display in portrait — the
  hinge then runs across the middle; half-open in landscape is a book):
  Camera puts the viewfinder on the top half only and every control on a dark
  gray deck (`OokoTheme.cameraDeck`) on the bottom half, in a grid: Back
  top-left, flashlight top-right (always there; dimmed when the camera has no
  light), My Photos bottom-left, flip bottom-right, all 100pt, with the 132pt
  shutter in the middle. Detected with `UIHingeInteraction`
  (`LaptopPostureReader`); flat open or closed keeps the normal layout.
  Draw and Letters put the paper on the top half and the controls on a soft
  desk on the bottom half, the same in both: Back in the top-left corner, and a
  game-controller pair on the right — a big Check (up to 152pt) with the 88pt
  Eraser above it, nudged right. Letters centers its pill along the top; Draw
  puts My Drawings beside Back. Everything stays between the hinge and the
  tray: the tray's inset is measured from the safe area and this layout runs to
  the screen's edge, so the bottom safe area is added first.
- Back / Close circles are 64pt on phones (`OokoTheme.backButtonSize`, above
  the 60pt kid minimum) and bigger on big screens (`kidControls.back`).
- Letters crayon width: notch 3 of 5 for one letter or number; notch 2 for
  big + little (Aa), which are drawn smaller. Switching modes moves it again;
  kids can still pick another width in between.
- Photo grids: at least 3 columns; add columns as width allows (~160pt cells).
- Letters pace: never make kids wait on speech. Feedback badges are brief
  and don't block the pad; a good letter advances in ~0.7s.
- Letters writing lines: one barely-there reef-ink baseline (16%), drawn just
  under the letters' rounded bottoms so descenders clearly drop below it.
  Positioned from `LetterGuideLayout` (shared with `LetterJudge`). Size is fixed
  per mode so the line never jumps between letters. No top or dashed middle
  line: Intern's x-height still sits ~75% of the cap, so a middle line looks
  off-centre next to school-paper habits. Revisit with a school-proportioned font.
- Letters checking favours real attempts: a messy but well-formed letter (even
  off-centre or small) passes; scribbles that fill the letter's gaps never do.
  A near miss (ink on every letter, most of the shape traced) gets a second look
  from on-device Apple Intelligence (iOS 27+ vision): it reads each failing
  letter without being told the answer, and a match passes. The chip says
  “Ooko is looking…” for the ~1s this takes; it never turns a pass into a fail.
- Letters case switch is ABC / abc / Aa (big + little side by side) / 123
  (numbers 0–9, same pad, checking and coach lines; switching between letters
  and numbers starts at A or 0).
- Letters try again: the pad shakes, then the miss is wiped (~0.5s) so kids
  retry on a clean page; skipped if they've already added strokes; two-finger
  tap brings it back.
- Letters show-letter (eye) off: a miss or blank check still shows the guide,
  but only for that letter — the next letter starts hidden again.
- Letters lowercase: ABC / abc toy switch atop the picker; guide letters use
  Intern Bold. The schoolbook “a” is Intern’s glyph `a.1` (OpenType `cv11`),
  drawn by name because the character map does not apply that feature.
  Avoid “big” wording in lowercase coaching. Intern’s “g” is the double-story
  print form. Checking compares the crayon to that Intern guide, and also to
  the other common forms (bars on I and J, a crossbar on 7 or z, one or two
  stories of a and g, open or closed 4). A scribble still fails.
- Letters feedback is always visual too: a 132pt toy badge on the pad —
  kelp check + sun stars (success), sun ↺ + gentle wiggle (try again), aqua
  drawing hand (draw first). The picker speaker tile can mute Ooko entirely.
- Letters speaks with bundled Ooko-voice clips (offline); regenerate with
  `scripts/generate-letter-voice.py` whenever coach lines change.
- Ooko's Letters voice is warm and encouraging, like a kind teacher talking
  with a real person: upbeat but grounded, never squealing, sing-song or baby
  talk. Try-again lines are soft and on the kid's side, never bossy. Praise
  says what they did and notices effort ("You made an A! You took your time
  with that one.", "You worked hard on that.") rather than "Great job!".
  Every 20th success in a visit, an effort line replaces the praise ("Wow,
  you really like learning!"), cycling so none repeats back to back.

## Kid home (MVP)

- Peach→blue full-bleed gradient via `SoftReefHomeBackground` (water at the
  bottom for floating Ooko).
- Live kid apps only: **Camera, Photos, Draw** (grid).
- Equal activity cards — `SoftReefToyTile` + `SoftReefPressStyle` (toy lip, not
  glass). Camera is not a permanent “hero” product.
- Idle Ooko in a bottom companion zone. Tap opens Talk (icons scatter away;
  Ooko floats up on a blue water wash). Camera / Photos / Draw tiles stay the
  activity apps — Talk is not a grid icon.
- **The kid's circle** top-left: their picture, or the first letter of their
  name on their color (`KidAvatarView`, six Soft Reef colors), with their name
  under it. Standard kid size. Tapping it opens **Who's playing?**: every
  kid's big circle with their name, and a dashed plus to add a kid. The same
  screen opens on launch (and after 10 minutes away) when there are two or
  more kids.
- **Changing a profile** (`ProfileEditView`): a foam pencil circle sits on the
  lower right edge of each kid's circle on Who's playing?. It opens one
  screen: the big circle, the name box, the coral camera circle (a new
  selfie) and the six color dots. Green check bottom-right saves; Back leaves
  it as it was. No pencil when a parent locked that kid's profile in Settings.
- **New kid** (`ProfileCreationView`): three steps, one question each — "What's
  your name?", "How old are you?" (big number circles 2–12), then the picture
  (selfie in a big circle with the front camera, keep or try again; or a color
  for the letter). Back top-left, a green arrow (check on the last step)
  bottom-right, like Check in Draw and Letters.
- **Profile picture from Photos** (parent, in Settings): a native-looking
  move-and-zoom screen with the avatar circle (`AvatarCropView`), Cancel and
  Choose. Not Soft Reef: it is a parent screen. Tapping the picture in
  Settings opens it again on the picture as it was before cropping.
- **Settings** = small, low-contrast gear top-right on **Who's playing?**
  (parent entry; not a toy tile, and not on Home, where it sat until
  2026.11.15.3). Settings opens as a sheet with Done.
  Settings starts with **Whose settings** (every kid, a checkmark on the one
  shown, Add a kid): it sets the context for everything below it.
  A tap only shows "Hold for grown-ups". Holding 1.5s fills a ring, then the
  parent gate asks "Type these numbers: seven, three, nine" on its own keypad
  (`ParentGate`, native iOS look). Trash, in the My Photos ⋯ menu, asks the
  same question. Every parent-only screen goes behind this gate.

### Activity icons (starting set — not final)

Object-only glyphs (never Ooko). SF Symbols are placeholders until Soft Reef
custom art lands. Only Camera’s metaphor is locked for now:

| Activity | Direction | Placeholder |
|---|---|---|
| **Camera** | Chunky toy camera — readable at a glance | `camera.fill` (heavier / larger than siblings) |
| Photos | Photo stack / album — may evolve | `photo.fill.on.rectangle.fill` |
| Draw | Brush on wood palette — may evolve (crayon later) | `paintbrush.pointed.fill` |
| Settings | Subtle gear, top-right on Who's playing? — not a grid icon | `gearshape.fill` @ ~38% Reef Ink |

Photos / Draw icons can change without rewriting the home layout.

## Anti-patterns

- Purple glass / glow on every control
- Two Ookos (including splash overlapping home)
- Emoji or Ooko face as activity icons
- Placeholder Stories/Music tiles “for later”
- Nested cards, pill clusters, dashboard chrome on kid home
- Making deletion look like a fun kid toy
- Blocking capture/save/navigation on animation

## Motion

- Press: ~96% scale, 3–4pt down, ~80–100ms
- Camera save: freeze → frame → fly to thumbnail (&lt;1s)
- One dominant motion per event; Ooko idle is the only ambient loop
- Reduce Motion: short fades, no travel spins
- Broken/missing Rive never blocks core flows

## Camera, Photos, Draw (shipped behavior)

- Private sandbox — no network unless a parent turns on iCloud sync; the only Photos-library touch is the
  add-only Save to Photos (download) button in the photo viewer
- Camera: Soft Reef coral shutter + foam toy chrome (not glass); back chevron;
  flashlight toggle; selfie flip (bottom trailing); focus; hardware shutter;
  fly-to-thumbnail
- Photos: image-first grid; Soft Reef foam toy chrome on detail / ⋯ (not glass);
  soft-delete Trash; 30-day purge
- Draw: notepad stack under the pad; green check (top trailing) saves ink into
  My Drawings (not Photos) and starts a new page; the pink eraser to its left
  (same as Letters) wipes the page in place — two-finger tap brings it back. Back chevron top leading, then a circle showing the latest drawing —
  tap for My Drawings; tap a drawing to put it back on the pad and keep
  editing (saving again updates it, no copy; erasing starts a fresh drawing so
  the saved one stays). Long-press a drawing to save it to Photos or delete it. No undo button — two-finger tap undoes. PencilKit tray on the
  short edge. Leaving Draw keeps the current page as a draft.

## Talk (intelligence) — prototype

Tap home Ooko → blue water scene (not the Camera app). Pipeline:

1. **Listen** — hold-to-talk mic → `SpeechAnalyzer` + `DictationTranscriber`
   (`atypicalSpeech` hint for kid voices). Speech stack prewarms on enter so
   hold can start the mic quickly.
2. **Think** — on-device `SystemLanguageModel` / `LanguageModelSession`
   (Foundation Models / Apple Intelligence). Kid name + age from Settings shape
   the reply.
3. **Speak** — `AVSpeechSynthesizer` with the best installed voice (premium /
   enhanced / neural) and `usesApplicationAudioSession = false` for clearer
   neural output. Parents can download higher-quality voices in
   Settings → Accessibility → Spoken Content → Voices.

Photos stay sandbox-only. Talk may use network later for speech-asset download
and optional **Private Cloud Compute** (same session API; not wired yet).

Talk rules that hold for every model:

- **Kids never see a system prompt or a technical message.** Parents allow the
  microphone in setup or Settings. When Talk can't work (no permission, no key,
  no network) the child sees a sleeping-moon picture with "Ooko can’t talk
  right now" and "Ask a grown-up", and hears it once per visit. The reason goes
  to Settings → Talk access (`TalkDiagnostics`).
- **Safety rules are fixed.** `TalkPromptSettings.safetyRules` is sent after
  the personality prompt a parent can edit, and can't be edited or removed.
  `TalkReplyFilter` is a last check on the words Ooko says.
- **Parents can read what was said.** Each visit is saved as text on the
  device (`ConversationStore`, 30 days, no audio) and shown in Settings →
  Conversations, with a switch to stop saving.

## Accessibility

- Icon-only controls have labels; color is never the only signal
- WCAG AA text; Reef Ink on bright fills (spot-check Sun)
- Support Reduce Motion and silent mode
