# Scroll the Fables

An iPhone reading app that brings illustrated Aesop fables to bedtime. Children can browse one fable at a time, follow the narration, and explore the moral and discussion questions with a parent. The bundled library is available offline; an online CloudKit catalogue can deliver additional fables.

Built with **SwiftUI**, **StoreKit 2**, and **CloudKit**. Requires **iOS 17 or later**.

## Run locally

You’ll need macOS, Xcode with an iPhone simulator installed, and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The repository includes the bundled artwork, music and narration; no API keys are required for the simulator build.

```sh
git clone git@github.com:sezzo3/scroll-fables.git
cd scroll-fables
brew install xcodegen
xcodegen generate
open 'Scroll the Fables.xcodeproj'
```

Select the **ScrollFables** scheme and an iPhone simulator, then run. If you change project settings, edit `project.yml` and regenerate the project rather than editing the generated settings by hand.

## Verify changes

```sh
python3 Scripts/check_resources.py
python3 Scripts/test_final_policies.py
python3 Scripts/test_apply_audit_fixes.py
python3 Scripts/test_asc_signing.py
```

Run the UI suite with **Product → Test** in Xcode. The `UITests/` suite covers feed navigation and localisation, among other behaviours.

### Purchases and CloudKit

- **Simulator:** The Run scheme points to `Configuration/Products.storekit`. Use it to exercise the monthly and yearly subscriptions, the lifetime purchase, and Restore without making a real purchase.
- **Physical device:** Use TestFlight and a Sandbox Apple Account to check actual sandbox transactions. For Family Sharing, test both access via a second account that did not purchase directly and loss of access after sharing stops. A Restore success message alone does not verify either ownership type or revocation.
- **CloudKit:** The bundled library is the local baseline. Verification of the live catalogue needs the project’s authorised CloudKit container and a properly signed build.

## Project map

| Path | Purpose |
| --- | --- |
| `App/`, `Views/` | App entry point, reader, study screens, bedtime controls and paywall |
| `Models/`, `Data/` | Fable models, catalogue loading and content access |
| `Services/` | StoreKit, CloudKit, playback, reminders and progress |
| `Resources/` | Fable catalogue and localised UI strings |
| `art/`, `narration/`, `music/` | Bundled illustrations and audio |
| `Scripts/`, `UITests/` | Validation scripts and regression tests |
| `AppStore/`, `policies/` | Store listing copy and policy source files |

## Release source

This public source snapshot is based on the code used for App Store build **2.0 (12)**. It also includes subsequent store listing edits, documentation and the bundled artwork needed by a fresh checkout. A build from `main` is not the original submitted binary.

## Policies and access

- [Privacy Policy](https://thecurtain.online/app-privacy/)
- [Terms of Use](https://thecurtain.online/app-terms/)
- [Family Information](https://thecurtain.online/app-family/)
- [GDPR Information](https://thecurtain.online/app-gdpr/)

Public visibility is not an open-source licence. No licence is granted for the app code or bundled media. Keep signing keys, provisioning material, credentials and exported builds outside Git.
