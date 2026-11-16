# Ooko

Private, locked kid camera with a friendly octopus companion.

Ooko turns an unused iPhone into a calm, single-purpose device for young
children. Photos remain inside the app sandbox and never enter the system
Photos library. Guided Access keeps kids inside the app.

## What kids can do

- **Camera and gallery.** A custom camera, a private gallery, and a Trash for
  deleted photos.
- **Draw.** PencilKit crayon tools on a Soft Reef canvas.
- **Letters.** Trace A–Z with a letter guide, crayon tools, Ooko voice coaching,
  and a green check that judges the letter.
- **Talk.** Hold to talk to Ooko. The parent picks the brain in Settings:
  Apple Intelligence (on-device, works offline when the models are ready) or
  a cloud voice (needs network, and an API key the parent pastes in Settings).
  The mic stays off while Ooko replies. Parents can read what was said in
  Settings → Conversations.

## Requirements

- Xcode 26+
- XcodeGen (`brew install xcodegen`)
- iOS 26+

## Open and run

```bash
cd ~/dev/ooko
xcodegen generate
open Ooko.xcodeproj
```

Select an iPhone Simulator to explore the UI. Camera capture requires a
physical iPhone.

## Structure

```text
Ooko/
├── Ooko/              SwiftUI app sources
├── OokoTests/         local-storage tests
├── docs/              product, design, and release docs
├── scripts/           TestFlight archive/upload tooling
└── project.yml        XcodeGen source of truth
```

## Privacy

Ooko requests camera, microphone, and speech-recognition access. Captured
JPEGs, thumbnails, and metadata are stored in Application Support with file
protection. They are part of the device's backup, and go to the family's
private iCloud database only if a parent turns on iCloud sync in Settings.

Talk is the only networked feature. With Apple Intelligence it stays on-device;
with Gemini Live, audio goes to Google's Live API while a turn is active, and
the parent's Gemini key is read from `GEMINI_API_KEY` in `.env.local` by
`scripts/sync-secrets.sh`. Everything else works offline.

## Apple setup

- Bundle ID: `com.gsv.ooko`
- Team: `WZRRA4NFBY`
- SKU suggestion: `ooko-ios`
- Marketing version: `1.0`
- Build convention: `YYYY.MM.DD.N`

Register the explicit App ID before creating the App Store Connect record.
