# Ooko context map

Ooko v0.1 has no model, prompt, backend, telemetry, or remote user context.

## Local state

| Data | Storage | Purpose |
|---|---|---|
| Parent setup complete | `AppStorage` | Skip setup on later launches |
| Original JPEGs | Application Support | Full-screen private photos |
| 360px thumbnails | Application Support | Fast gallery rendering |
| Capture metadata | `photos.json` | Ordering and accessibility labels |
| Talk transcripts | `Application Support/OokoConversations/*.json` | Parents read what was said; text only, 30 days, can be turned off |
| Last Talk problem | `UserDefaults` | Tells a parent why Talk couldn't work |

## Explicitly absent

- User identity
- Child profiles
- Location
- Contacts
- Photos-library data
- Analytics events
- Network requests

Any future AI feature needs a separate threat model and parent-consent design
before this document can describe prompt context.
