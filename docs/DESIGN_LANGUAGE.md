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
subtle top-right gear (not a grid app).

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
- Phone: portrait for home / photos / setup; Camera + Draw may rotate.
- iPad: all orientations; home tiles size-to-fit (no landscape scroll).
- iPhone Duo: cover display follows phone rules; inner display (regular/regular)
  rotates freely, uses big phone-sized home tiles, and floats the Draw picker at
  the bottom. Branch on size classes, never on device idiom alone.
- iPhone Duo laptop posture (hinge partly open, inner display in portrait — the
  hinge then runs across the middle; half-open in landscape is a book):
  Camera puts the viewfinder on the top half only and every control on a dark
  gray deck (`OokoTheme.cameraDeck`) on the bottom half, in a grid: Back
  top-left, flashlight top-right (always there; dimmed when the camera has no
  light), My Photos bottom-left, flip bottom-right, all 100pt, with the 132pt
  shutter in the middle. Detected with `UIHingeInteraction`
  (`LaptopPostureReader`); flat open or closed keeps the normal layout.
  Draw does the same: the page sits on the top half, and Back, My Drawings,
  Eraser and Check (76pt) sit on a soft desk on the bottom half above the
  PencilKit tray. Letters: pad on the top half; on the desk, Back in the
  top-left corner, the letter pill centered along the top, and a
  game-controller pair on the right — a big Check (twice the eraser) with the
  76pt Eraser above it, nudged right.
- Back / Close circles are 64pt (`OokoTheme.backButtonSize`, above the 60pt
  kid minimum) on every kid screen; 76pt on the laptop-posture deck.
- Letters layout: the pad runs to the top of the screen with Back on its
  top-left corner. Eraser · letter pill · Check sit along the pad's bottom
  edge; the pill opens the letter picker. The picker sheet is only as tall as
  its grid (at most 85% of the screen) so its grab handle never sits at the
  top edge, where pulling it down opens system Search; tapping above the sheet
  also closes it.
- Draw: the paper runs to the top with Back on its top-left corner, the same
  spot in every orientation. Portrait: My Drawings (left-aligned with the paper)
  and Eraser + Check (right-aligned) sit in a row between the paper and the
  tray, all 64pt like Back. Landscape: the paper is full width; with the tray
  floating along the bottom (iPad, iPhone Duo inner display) My Drawings sits
  left of it and Eraser + Check right of it, up to 64pt and shrinking (to 48pt)
  if the sides are narrow. Phone landscape docks the tray on the trailing edge,
  so the buttons get a 54pt row under the paper instead. The iPad tray floats
  taller than the phone's, so its bottom inset is bigger (128pt vs 86pt).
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
- **Settings** = small, low-contrast gear top-right (parent entry; not a toy tile).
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
| Settings | Subtle gear, top-right — not a grid icon | `gearshape.fill` @ ~38% Reef Ink |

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

- Private sandbox — no network in MVP; the only Photos-library touch is the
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
