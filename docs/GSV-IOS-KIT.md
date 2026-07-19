# GSV iOS kit

Shared GSV SwiftUI lives at
[`gsv-ios-kit`](https://github.com/jamesalmeida/gsv-ios-kit).

Ooko intentionally does **not** link the package in v0.1:

- Ooko targets iOS 17 for older repurposed phones.
- gsv-ios-kit currently targets iOS 26.
- The camera/gallery UI is product-specific.

If deployment targets align later, add the package by git URL with an exact
version tag—never a local `path:` dependency. `GSVAbout` would be the first
appropriate product for a future parent settings/build screen.

Propose kit extraction only for genuinely cross-app presentation code. Keep
Ooko storage, camera, Guided Access behavior, and future child-safety logic in
this repository.
