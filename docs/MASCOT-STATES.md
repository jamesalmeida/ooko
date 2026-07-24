# Ooko mascot states (Rive prep)

Soft Reef MVP rule: **at most one Ooko on screen**. Prefer one persistent
Rive host that changes state / position rather than spawning a second instance.

Use this map to export animations and wire `OokoMascotHost` later.

## States to prepare

| State ID | When | Motion (kid-readable) | Duration | Notes |
|----------|------|------------------------|----------|--------|
| `splash` | Cold launch only | Settle / small intro, then hold | ~0.8–1.1s hold | Skip if Reduce Motion or missing `.riv` |
| `homeIdle` | Kid home, no modal | Low bob + blink / breathe | Loop 2.5–4s | Only ambient motion on home |
| `homeWave` | Optional: return from an app | One short hello | 600–900ms | Then back to `homeIdle` |
| `exitHome` | Leaving home → Camera / Draw / Photos | Swim / drift toward edge or down | 320–450ms | Finish before destination shows its own Ooko (usually none) |
| `enterHome` | Returning to home | Swim / settle into companion zone | 320–450ms | Single instance relocates |
| `cameraAway` | Live camera | Offscreen / absent | — | Viewfinder owns attention; **zero Ooko** |
| `drawAway` | Active drawing | Offscreen / absent | — | Canvas owns attention; **zero Ooko** |
| `photosEmpty` | Photos with no images | Gentle peek or sit near empty message | Loop soft or hold | Relocate home Ooko here; don’t add a second |
| `photosPopulated` | Photos with content | Absent | — | Grid owns attention |
| `saveReact` | After draw save / camera save (optional) | One happy react | 600–900ms | After UI already saved; never block save |
| `talkWater` | Tap home Ooko → Talk scene | Float up + scale down; icons scatter | ~700ms enter | Full-bleed blue water; red X exits; no second Ooko |
| `talkListen` | Future Talk app | Listening pose | Hold / loop | Networked voice chat (future) |
| `talkSpeak` | Future Talk app | Talking pose | Loop while TTS/LLM audio | Same single instance |
| `talkThink` | Future Talk app | Soft “thinking” | Loop | Keep calm; no frantic loops |

## Transitions (handoffs)

```text
splash ──► homeIdle
homeIdle ──exitHome──► (destination: cameraAway | drawAway | photos*)
(destination) ──enterHome──► homeIdle  (optional homeWave once)
homeIdle ──► photosEmpty   (only if navigating to empty Photos; relocate)
photosEmpty ──► homeIdle   (back)
* ──saveReact──► previous state   (optional, never blocks I/O)
```

## Hard rules for animators / eng

1. **One visible Ooko** — partial counts; splash and home must not overlap.
2. **Zero Ooko is valid** — Camera, Draw, populated Photos.
3. **UI responds first** — press/navigation feedback before character flourish.
4. **Reduce Motion** — replace travel with short fade/opacity; keep idle tiny or static.
5. **Missing asset** — never block launch, capture, save, or navigation.
6. **No Ooko in activity icons** — camera / photos / draw / settings art stays object-only.
7. **Sounds** — optional later; never loop with idle; parent toggle independent of camera.

## Suggested Rive file layout

Keep `ooko_idle.riv` for splash + home until exports grow, then either:

- **One file** with artboard/state machine inputs: `state` enum or booleans
  (`isListening`, `isSaving`, …), or
- **Small set of files** (`ooko_idle`, `ooko_react`, `ooko_talk`) swapped by
  `OokoMascotHost` with a hard mutex so two never mount together.

## Open decisions (validate in prototype)

- Exact home companion-zone size / safe-area padding above home indicator.
- Whether Photos empty-state uses `photosEmpty` or stays Ooko-free with copy only.
- Whether `saveReact` appears on home after camera, or only after Draw tear-away.
- Default for character sound: off until parent enables, vs soft default.

## Future: Talk (intelligence)

Talk may stay on-device for simple turns (`talkListen` / `talkSpeak` /
`talkThink`) and only go online for heavier tasks + parent alerts. Design still
uses this state table; routing and privacy UX live in PRD, not motion.
