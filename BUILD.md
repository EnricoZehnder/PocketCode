# Building PocketCode

PocketCode is a native SwiftUI/UIKit app (Swift 6, iOS 17+). The repository includes
`PocketCode.xcodeproj`, generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen).
When you add or remove files, regenerate it with `xcodegen generate` so the project never drifts
from the source tree.

## Requirements

| Tool | Version |
|---|---|
| macOS | 14.5 or later |
| Xcode | 16.0 or later (Swift 6 toolchain, iOS 18 SDK). CI uses Xcode 16.4. |
| XcodeGen | 2.40+ (`brew install xcodegen`). Only needed to regenerate the project |
| Device | iPhone with iOS 17 or later (designed for iPhone 16 Pro) |

Swift Package Manager fetches the dependencies automatically:

- [Runestone](https://github.com/simonbs/Runestone): code editor view, Tree-sitter highlighting, line numbers, code folding
- [TreeSitterLanguages](https://github.com/simonbs/TreeSitterLanguages): grammars for the 17 supported languages
- [ZIPFoundation](https://github.com/weichsel/ZIPFoundation): ZIP import/export and backups

Prettier, Sucrase and marked come pre-bundled as JavaScript files in `PocketCode/Resources/JS`.

## 1. Open the project in Xcode

```bash
git clone <this repo> && cd PocketCode
open PocketCode.xcodeproj        # or: brew install xcodegen && xcodegen generate
```

Xcode resolves the Swift packages the first time you open the project. This takes a minute,
because the Tree-sitter grammars are C code.

## 2. Run on a simulator

Select the **PocketCode** scheme and an *iPhone 16 Pro* simulator, then press ⌘R.
Press ⌘U to run the test suite: unit tests plus a WebKit integration test that drives the
eye-button preview end to end.

## 3. Run on your iPhone (Xcode signing)

1. In Xcode, select the **PocketCode** target, then open *Signing & Capabilities*.
2. Tick *Automatically manage signing* and pick your **Team**. A free Apple ID works.
3. If `com.enrixo.pocketcode` is already taken for your team, change the bundle identifier
   (for example to `com.<you>.pocketcode`).
4. Connect the iPhone, select it as the run destination, and press ⌘R.
   - On iOS 16 and later, turn on *Settings › Privacy & Security › Developer Mode* first.
   - With a free account, trust the certificate under *Settings › General › VPN & Device Management*.

The app needs no special entitlements: no App Groups, iCloud or Push. Free accounts can sign it as is.

## 4. Export an IPA

### a) Unsigned IPA for SideStore / AltStore (no Apple developer account needed)

```bash
xcodegen generate
xcodebuild build -project PocketCode.xcodeproj -scheme PocketCode -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
mkdir -p Payload && cp -R build/Build/Products/Release-iphoneos/PocketCode.app Payload/
zip -qry PocketCode.ipa Payload && rm -rf Payload
```

SideStore and AltStore re-sign the app with your own Apple ID when they install it, so an
unsigned IPA is the right input for them.

### b) Signed IPA with your developer account

In Xcode, choose *Product › Archive*, then in the Organizer *Distribute App › Release Testing
(Ad Hoc)* or *Development*. Xcode signs the archive and exports a `.ipa`.

### c) GitHub Actions (automatic)

`.github/workflows/ios.yml` runs on every push and pull request. It:

1. generates the project with XcodeGen and resolves the Swift packages,
2. builds a Release binary for `generic/platform=iOS` without code signing,
3. packages `PocketCode.ipa` and uploads it as the **PocketCode-ipa** workflow artifact,
4. runs the full test suite on an iPhone 16 Pro simulator.

**Publishing a release:** bump `MARKETING_VERSION` in `project.yml`, add a matching
`## [x.y.z]` section to `CHANGELOG.md`, and push a commit to `main` whose message contains
`[release]` (or push a `vX.Y.Z` tag). The workflow builds and tests the app, creates the
`vX.Y.Z` tag and GitHub Release, and attaches `PocketCode-X.Y.Z.ipa` with the changelog notes.
The workflow run number becomes the build number.

## 5. Install with SideStore

1. Install SideStore on your iPhone (see <https://sidestore.io>) and set up its pairing file and
   anisette server.
2. Copy `PocketCode.ipa` to the iPhone (AirDrop, the Files app, or iCloud Drive).
3. In SideStore, open **My Apps**, tap **+**, and choose `PocketCode.ipa`.
4. SideStore signs the app with your Apple ID and installs it. With a free Apple ID, refresh the
   app in SideStore at least every 7 days.

AltStore works the same way: *My Apps › +* and pick the IPA.

### Free Apple ID limits

- 3 sideloaded apps at once, and certificates expire after 7 days (refresh in SideStore/AltStore).
- The bundle identifier is rewritten by SideStore. Data stays intact between refreshes as long as
  you don't delete the app.

## Troubleshooting

| Problem | Fix |
|---|---|
| `xcodegen: command not found` | `brew install xcodegen` |
| Package resolution fails | *File › Packages › Reset Package Caches*, then build again |
| "Untrusted Developer" on launch | *Settings › General › VPN & Device Management*, then trust your Apple ID |
| SideStore: "App ID limit reached" | Remove another sideloaded app or wait 7 days |
| Signing error: bundle ID unavailable | Change `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` and regenerate |
