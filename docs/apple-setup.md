# Apple setup: signing, App Store Connect, TestFlight (S0-09)

Task S0-09 is done when **a signed build installs from TestFlight**. The project side is
prepared; the steps below need your Apple account. Do them in order.

## 0. Run on your own iPhone first (optional, free)

The device measurements in S0-03 (solver) and S0-06 (renderer) only need the app on your own
iPhone, not TestFlight. A free Apple ID is enough for that:

1. In Xcode, Settings > Accounts, add your Apple ID. Xcode creates a "Personal Team".
2. Copy `ios/Config/Signing.local.xcconfig.example` to `ios/Config/Signing.local.xcconfig`. Set
   `DEVELOPMENT_TEAM` to the Personal Team ID (shown in Xcode's account details) and
   `BUNDLE_ID_PREFIX` to a reverse domain you control, for example `com.yourname`.
3. `make ios-project`, open `ios/RubikSolver.xcodeproj`, connect the iPhone, select it as the
   run destination, and press Run. Enable Developer Mode on the phone when asked.

Free provisioning profiles expire after seven days; reinstall from Xcode when that happens.

## 1. Apple Developer Program

Enrol at developer.apple.com/programs (annual fee).

- **Individual**: your personal name is shown as the seller on the App Store.
- **Organization**: the organization's name is shown; needs a D-U-N-S number and a legal
  entity, and takes longer.

When it is active, note the **Team ID** (Account > Membership details) and put it in
`ios/Config/Signing.local.xcconfig` in place of the Personal Team ID.

## 2. Bundle ID and App Store Connect record

1. Decide the bundle ID: `<BUNDLE_ID_PREFIX>.RubikSolver`. It cannot be changed after the
   first upload.
2. In App Store Connect > Apps > New App: platform iOS, a name (must be unique on the store),
   primary language English (D-008), the bundle ID (register it under Certificates, IDs &
   Profiles > Identifiers first if it is not offered), and a SKU of your choice.
3. Complete the age-rating questionnaire (D-009). It has been mandatory since 31 January 2026.
4. App Privacy: declare that the app collects no data. This must match
   `ios/RubikSolver/PrivacyInfo.xcprivacy`.

## 3. Archive and upload

```sh
make archive     # signed Release archive; build number defaults to the commit count
make upload      # export and upload to App Store Connect
```

The first `make archive` with `-allowProvisioningUpdates` lets Xcode create the distribution
certificate and profile; Xcode must be signed in to the account. Alternatively, open the
archive in Xcode's Organizer (Window > Organizer) and use Distribute App.

- The marketing version comes from `VERSION` (`docs/VERSIONING.md`). It is `0.0.0` until M0
  is released; if App Store Connect rejects that, release M0 first (`0.1.0`) or ask before
  changing `VERSION`.
- Every upload needs a higher build number than the previous one. Override with
  `make archive ARCHIVE_BUILD_NUMBER=<n>` if needed.
- `ITSAppUsesNonExemptEncryption` is set to `NO`, so uploads skip the export compliance
  question.

## 4. TestFlight

1. Wait for the build to finish processing in App Store Connect (TestFlight tab).
2. Internal testing: add yourself as an internal tester; no review is needed.
3. Install the TestFlight app on the iPhone, accept the invitation, and install the build.

That completes S0-09. External testers (S1-25, S1-26) need a short beta review first; allow a
few days.

## Afterwards

- Record the Team ID and bundle ID decision in `docs/DECISIONS.md`.
- Back up the signing identity and your App Store Connect access separately from this Mac
  (Implementation Plan §9).
