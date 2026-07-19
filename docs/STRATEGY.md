# Ooko implementation strategy

## Principle

Prove the locked, private-device model before adding entertainment breadth.
Every v0.1 decision should make camera capture safer, clearer, or faster.

## Stage 0 — Buildable foundation

1. Generate `Ooko.xcodeproj` from `project.yml`.
2. Build and run parent setup/home/gallery in Simulator.
3. Unit test local save, reload, thumbnail, and delete.
4. Publish a private GitHub repository.

## Stage 1 — Physical-device proof

1. Register the App ID and add the development profile.
2. Install on the oldest available iOS 17 iPhone.
3. Grant camera permission.
4. Verify a capture never enters Photos.
5. Relaunch and verify persistence.
6. Enable Guided Access and complete every kid flow.

## Stage 2 — First TestFlight

1. Add the final app icon.
2. Create the App Store Connect record.
3. Configure `.env.local` with the ASC Admin key.
4. Update release notes and build number.
5. Archive and upload with `scripts/archive-testflight.sh --confirm`.

## Guardrails

- No networking packages
- No Photos framework
- No telemetry
- No parent settings unless device testing demonstrates a blocker
- No mascot animation work before the core flow succeeds with children
