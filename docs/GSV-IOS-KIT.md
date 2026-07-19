# GSV iOS kit

Shared GSV SwiftUI lives at
[`gsv-ios-kit`](https://github.com/jamesalmeida/gsv-ios-kit).

Ooko links **`GSVAbout` only** (exact tag `0.2.25`) for Settings → Build /
release notes. It does not use `GSVChatUI`.

Because the kit’s package platform is iOS 26, Ooko’s deployment target matches
(`26.0` in `project.yml`). Add the package by git URL with an exact version
tag—never a local `path:` dependency.

```swift
import GSVAbout

Form {
    GSVBuildSection()
}
```

Bundle `Ooko/Resources/RELEASE-NOTES.md` in the app target (already wired in
`project.yml`).

Propose further kit products only for genuinely cross-app presentation code.
Keep Ooko storage, camera, Guided Access behavior, and child-safety logic here.
