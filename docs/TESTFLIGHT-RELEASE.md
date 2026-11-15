# Ooko TestFlight release

Ooko cannot upload until James registers `com.gsv.ooko` and creates the Ooko
App Store Connect record.

## One-time setup

1. Apple Developer → Identifiers → create explicit App ID `com.gsv.ooko`.
2. App Store Connect → New App:
   - Name: Ooko
   - Bundle ID: `com.gsv.ooko`
   - SKU: `ooko-ios`
3. Add an opaque 1024×1024 app icon.
4. Copy `.env.example` to `.env.local` and set:
   - `OOKO_ASC_KEY_ID`
   - `OOKO_ASC_ISSUER_ID`
5. Put `AuthKey_<KEYID>.p8` in
   `~/.appstoreconnect/private_keys/`.

The API key must have Admin permission for cloud-managed signing.

## Every release

1. Update `CURRENT_PROJECT_VERSION` (`YYYY.MM.DD.N`) in `project.yml`.
2. Run `xcodegen generate`.
3. Update both release-note files.
4. Build/test on Simulator and camera-test on device.
5. Commit and push the exact source.
6. With explicit approval:

```bash
bash scripts/archive-testflight.sh --confirm
```

Use `--archive-only` to rehearse without burning a build number.

Release builds carry no cloud voice API keys. The script checks the generated
`Secrets.swift` and the archived binary and stops before upload if it finds
one. After installing a build, paste the key once in Settings → Talk model; it
stays in that phone's Keychain across updates.

The export script sets `manageAppVersionAndBuildNumber=false`; never let
Organizer replace the committed date build number.

## Deep link (open TestFlight → Ooko)

**https://testflight.apple.com/v1/app/6792411014**

Include this as a tappable link in every post-upload ship reply (next to
the `YYYY.MM.DD.N` build number).
