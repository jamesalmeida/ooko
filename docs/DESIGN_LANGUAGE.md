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
- Safe-area aware in every orientation

## Ooko companion

The v0.1 mascot is deliberately lightweight: a friendly octopus face on setup,
home, and empty gallery. It can react to successful saves through copy and
simple spring animation. Full character animation is deferred.

## Motion

- Press scale: 0.94–0.97
- Save feedback: short spring, under two seconds
- No endless ambient animation
- Respect Reduce Motion as the mascot becomes animated

## Camera and gallery

- Camera uses Ooko-owned full-screen chrome over a live AVFoundation preview.
- Captures freeze briefly, save automatically, and slide away without text.
- The latest-photo square is always reachable with one tap.
- Gallery is image-first with no labels over thumbnails.
- Full-screen photo controls are large circles at the top corners.
- Delete always asks for confirmation.

## Accessibility

- Every icon-only action has an accessibility label.
- Thumbnail labels include capture date and time.
- Color is never the only status signal.
- Text remains legible at larger Dynamic Type sizes.
