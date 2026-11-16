# Ooko context map

Ooko v0.1 has no model, prompt, backend, telemetry, or remote user context.

## Local state

| Data | Storage | Purpose |
|---|---|---|
| Parent setup complete | `AppStorage` | Skip setup on later launches |
| Kids (name, age, avatar color) | `Application Support/OokoProfiles/profiles.json` | Who can play; "Who's playing?" |
| Kid's profile picture | `OokoProfiles/<id>/picture.jpg` (480px square) | Their circle on Home and in the picker |
| Kid's settings | `UserDefaults` suite `com.gsv.ooko.profile.<id>` | Talk model, voice, prompt, saving conversations, Letters options |
| Original JPEGs | `OokoProfiles/<id>/Photos` | Full-screen private photos, per kid |
| 360px thumbnails | Application Support | Fast gallery rendering |
| Capture metadata | `photos.json` | Ordering and accessibility labels |
| Talk transcripts | `OokoProfiles/<id>/Conversations/*.json` | Parents read what was said; text only, 30 days, can be turned off |
| Last Talk problem | `UserDefaults` | Tells a parent why Talk couldn't work |

## Explicitly absent

- User identity (kid profiles are a first name, an age and a picture, on
  this device only; no accounts)
- Location
- Contacts
- Photos-library data
- Analytics events
- Network requests

Any future AI feature needs a separate threat model and parent-consent design
before this document can describe prompt context.
