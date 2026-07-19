# Ooko

Private, locked kid camera with a friendly octopus companion.

Ooko turns an unused iPhone into a calm, single-purpose camera for young
children. Photos remain inside the app sandbox and never enter the system
Photos library.

## Requirements

- Xcode 26+
- XcodeGen (`brew install xcodegen`)
- iOS 17+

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

Ooko v0.1 is offline. It requests camera access only. Captured JPEGs,
thumbnails, and metadata are stored in Application Support with file
protection and excluded from backup.

## Apple setup

- Bundle ID: `com.gsv.ooko`
- Team: `WZRRA4NFBY`
- SKU suggestion: `ooko-ios`
- Marketing version: `1.0`
- Build convention: `YYYY.MM.DD.N`

Register the explicit App ID before creating the App Store Connect record.
