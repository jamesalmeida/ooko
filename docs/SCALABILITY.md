# Ooko scalability and debt ledger

## v0.1 limits

The gallery loads metadata eagerly and image files on demand. This is suitable
for early family dogfood and hundreds of images.

## Watch points

- Move JPEG encoding and disk writes off the main actor if device testing shows
  capture stutter.
- Add an in-memory thumbnail cache if scrolling degrades.
- Paginate metadata only after real libraries justify it.
- Add disk-capacity checks and parent-facing cleanup before supporting very
  large collections.
- Migrate metadata to SwiftData only if richer querying becomes necessary.

## Privacy debt

There is no privacy debt in v0.1 from network or analytics dependencies because
none are present. Future sharing, sync, AI, or parent dashboards require:

- explicit parent consent
- retention/deletion policy
- transport and encryption design
- child-data review
- updated App Privacy labels

## Compatibility debt

iOS 17 excludes iPhone 8 and iPhone X. Lowering to iOS 16 is technically
feasible but needs separate device testing and should be a deliberate product
decision.
