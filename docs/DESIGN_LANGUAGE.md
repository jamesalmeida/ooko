# Ooko design language

## Character

Calm, friendly, capable, and visual. Ooko should feel like a real creative tool
made for small hands—not a noisy toy or miniature social network.

## Palette

- **Sand** — warm canvas
- **Ocean** — primary actions
- **Deep Ocean** — high-contrast details
- **Coral** — future celebratory accent, not destructive chrome
- **Foam** — cards and calm surfaces
- **Ink** — primary text

Avoid pure red except the system destructive confirmation action.

## Type

- Rounded bold display type for one-line kid prompts
- System text for parent setup and supporting information
- Minimal words on kid-facing screens
- Never rely on text alone when an icon can reinforce meaning

## Layout

- Primary controls: 62pt minimum height
- Camera action: intentionally oversized
- Corner radii: 18–36pt
- At least 10pt between gallery cells
- KidOS home, Photos, setup: portrait only
- Camera may rotate; returning home/photos snaps back to portrait
- Safe-area aware in supported orientations

## KidOS home

- Soft peach→blue full-bleed gradient (warm sky above, water below) so the
  idle octopus reads as floating at the bottom
- Large 2-column app grid with chunky rounded icons and short labels
- Live apps today: Camera, Photos, Draw, Settings
- Placeholder apps (Stories, Music) show a gentle “Coming soon”

## Draw

- White paper canvas with finger strokes only (no text prompts)
- PencilKit canvas + system `PKToolPicker` for inks and colors (pencil, pen,
  eraser, marker, crayon, watercolor, fountain pen, reed)
- On iOS 18+, the picker is limited to those kid tools (no lasso / ruler);
  reed requires iOS 26 (PencilKit content version 4)
- Do not autosave tool-picker state — stale custom items left a blank leading gap
- Top bar actions: undo, trash, save (close on the left)
- Save or trash peels the page away to a blank sheet; trash/save clear is
  undoable so an accidental discard can be brought back
- Save also stores the page in Photos
- Leave room in the grid model for future kid apps

## Ooko companion

The v0.1 mascot is deliberately lightweight: a friendly octopus face on setup
and empty gallery. Full character animation is deferred.

## Motion

- Press scale: 0.94–0.97
- Save feedback: freeze → frame → fly into thumbnail, under one second
- No endless ambient animation
- Respect Reduce Motion as the mascot becomes animated

## Camera and gallery

- Camera uses Ooko-owned full-screen chrome over a live AVFoundation preview.
- No title label in the camera chrome — close and macro only at the top.
- Tap the preview to focus/expose; a brief white square marks the point.
- Magnifier in the top-right toggles close-up / macro when the device supports it.
- Captures freeze full-frame, shrink to a white-framed card, then fall into the
  latest-photo square — no text.
- The latest-photo square is always reachable with one tap.
- Gallery is image-first with no labels over thumbnails.
- Full-screen photo controls are large circles at the top corners.
- Delete moves a photo to Trash immediately (no confirmation alert).
- My Photos has a top-right ⋯ menu with Trash; trashed photos auto-clear after 30 days.

## Accessibility

- Every icon-only action has an accessibility label.
- Thumbnail labels include capture date and time.
- Color is never the only status signal.
- Text remains legible at larger Dynamic Type sizes.
