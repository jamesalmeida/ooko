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

### iCloud sync (once)

Ooko's entitlements name the CloudKit container `iCloud.com.gsv.ooko`.

1. The first signed build (a device build from Xcode, or the archive script)
   turns on iCloud and Push Notifications for the App ID and creates the
   container. A container can never be deleted, so this is a one-way step.
2. Run a Debug build on a device or simulator signed in to iCloud, turn on
   Settings → iCloud → Sync with iCloud, and make a kid, a photo, a drawing
   and a Talk conversation. That creates the record types (`Kid`, `Photo`,
   `Drawing`, `Talk`) in the Development environment.
3. CloudKit Console → `iCloud.com.gsv.ooko` → Schema → Deploy Schema Changes
   to Production. TestFlight builds use Production: until this is done, sync
   in a TestFlight build fails to save anything.
4. After any change to the fields in `SyncRecords.swift`, repeat 2 and 3
   before uploading. Fields can be added, never removed or retyped.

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
