# Ooko context map

Ooko v0.1 has no model, prompt, backend, telemetry, or remote user context.

## Local state

| Data | Storage | Purpose |
|---|---|---|
| Parent setup complete | `AppStorage` | Skip setup on later launches |
| Kids (name, age, optional birthday, avatar color) | `Application Support/OokoProfiles/profiles.json` | Who can play; "Who's playing?"; Talk is told the age in years and months and when a birthday is within two weeks, never the birth date |
| Kid's profile picture | `OokoProfiles/<id>/picture.jpg` (480px square) | Their circle on Home and in the picker |
| The picture before cropping | `OokoProfiles/<id>/picture-original.jpg` (up to 2048px, this device only, not synced) | Lets a parent move and zoom the picture again in Settings |
| Kid's settings | `UserDefaults` suite `com.gsv.ooko.profile.<id>` | Talk model, voice, prompt, saving conversations, Letters options |
| Original JPEGs | `OokoProfiles/<id>/Photos` | Full-screen private photos, per kid |
| 360px thumbnails | Application Support | Fast gallery rendering |
| Capture metadata | `photos.json` | Ordering and accessibility labels |
| Talk transcripts | `OokoProfiles/<id>/Conversations/*.json` | Parents read what was said; text only, 30 days, can be turned off |
| iCloud sync on/off | `UserDefaults` (`iCloudSyncEnabled`) | Off by default; a parent's choice per device |
| iCloud sync bookkeeping | `Application Support/OokoSync/state.plist` (not backed up) | Where sync got to; what was last sent or received |
| Last Talk problem | `UserDefaults` | Tells a parent why Talk couldn't work |

## Explicitly absent

- User identity (kid profiles are a first name, an age and a picture, on
  this device only; no accounts)
- Location
- Contacts
- Photos-library data
- Analytics events
- Network requests, other than Talk's cloud voice and iCloud sync below

## iCloud sync (off by default)

When a parent turns it on, each kid's name, age, picture, settings, photos,
drawings and Talk conversations (text) are stored in the private CloudKit
database of the iCloud account signed in on the device, container
`iCloud.com.gsv.ooko`, zone `Ooko`. Only devices signed in to that account can
read them. Ooko's developer cannot. API keys never sync. Turning sync off
stops sending and receiving; it does not delete what is already in iCloud
(Settings app → iCloud → Manage Storage → Ooko does).

Any future AI feature needs a separate threat model and parent-consent design
before this document can describe prompt context.
