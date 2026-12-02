# Pocket Peek for iPhone

Native SwiftUI iPhone and iPad app, minimum iOS 17. It shares the existing Pocket Peek account and mobile API with Android. The project uses the current approved Folded Pocket logo, icon vectors, palette and bundled Padauk fonts.

## Open and build

Requirements: full Xcode with an iOS Simulator SDK, Ruby and `xcodeproj` 1.28.1. The Ruby generator is the source of truth for project membership. It discovers app Swift and Objective-C++ sources, includes fonts/privacy/license resources, and excludes portable voice test fixtures from the app. Regenerate after adding or removing a source or resource.

```sh
cd apps/ios
# Install once if the gem is not present:
gem install --user-install xcodeproj --version 1.28.1 --no-document
ruby scripts/generate-project.rb
open PocketPeek.xcodeproj
```

The shared scheme is `PocketPeek`. If `xcode-select` points at Command Line Tools while Xcode is installed, select Xcode for these commands without changing the machine-wide setting:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test
sh PocketPeek/Voice/tests/run-decoding-tests.sh
python3 PocketPeek/Voice/tests/run-download-tests.py
xcodebuild -project PocketPeek.xcodeproj -scheme PocketPeek \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO build
```

The shared Xcode scheme builds the local `PocketPeekCore` Swift package and links Microsoft’s native ONNX Runtime 1.24.2 XCFramework. On the first build the scheme downloads the official `Microsoft.ML.OnnxRuntime` NuGet archive from NuGet.org, verifies its pinned SHA-256, and installs the framework under the ignored `.native-dependencies/` directory. Subsequent builds reuse that installation. For a target-only build or prefetch, run `python3 scripts/prepare-onnxruntime.py` first. The speech models are downloaded separately when a user opts in. CI prepares the framework, tests the shared core, decoder and download logic, and builds for iPhone Simulator without signing.

## API configuration

The default is the existing HTTPS mobile API:
`https://budgetwis3.vercel.app/api/v1/`.
No API secrets or account credentials are embedded in the project. Normal sign-in obtains the user's bearer token, stored in Keychain.

For a local override, create ignored `Config/Local.xcconfig`. The checked-in default config includes it optionally, so no project regeneration is needed. For example:

```xcconfig
// The empty expansion prevents xcconfig from treating // as a comment.
BUDGETWISE_API_BASE_URL = https:/$()/your-preview.example/api/v1/
DEVELOPMENT_TEAM = YOUR_TEAM_ID
// Choose this before the first phone install if the default ID is unavailable.
PRODUCT_BUNDLE_IDENTIFIER = app.pocketpeek.yourname.ios
```

Project defaults apply when no local override exists. Command-line build settings can also override them. Keep the trailing `/api/v1/`. The app uses HTTPS, with no broad App Transport Security exception. A development server needs a suitable trusted HTTPS endpoint.

## Install on your own iPhone

Apple allows an app you develop to be installed directly through Xcode. In Xcode Settings, sign into your Apple Account yourself. Connect and trust the iPhone, enable Developer Mode if iOS requests it, select the iPhone as the run destination, and select your Personal Team under Signing & Capabilities. If Apple says the default bundle identifier is unavailable, choose a unique identifier for your team before building.

A free Personal Team's provisioning profile expires after **7 days**, so this route needs periodic rebuilds. Keep the same team and bundle identifier when updating the app, and do not uninstall it to resolve signing problems. Apple documents the free-account limitations in [Developer account overview](https://developer.apple.com/help/account/basics/about-your-developer-account).

For convenient beta installation and updates, **TestFlight** is the suitable Apple route. It requires Apple Developer Program membership, currently **US$99 per year** or local equivalent, and each beta build can be tested for **90 days**. Enrollment, payment, app registration, signing and upload are separate user-controlled steps. No enrollment, account mutation or upload is performed by this project generator or CI. See [membership](https://developer.apple.com/help/account/membership/program-enrollment/) and [TestFlight overview](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/).

## Voice, receipts and validation

Burmese speech runs on the phone using the existing Android model pair. The optional model download is about 1.11 GB; download and physical-iPhone inference need their own validation. Recognized words go to the existing text parsing endpoint only after consent. Audio stays on the phone. See [native voice details and license notices](PocketPeek/Voice/README.md).

Receipt and KPay capture uses the native camera or photo picker, then the existing scan API. Scan and voice results are reviewed before saving. AI processing requires internet and explicit first-use consent. Manual entries and the local ledger work without internet; budget-plan and month-end writes require the server.

A successful simulator build cannot establish camera, microphone, model memory/latency, signing, data transfer or real-device acceptance. Validate these on the intended iPhone before calling the port release-ready. Sign into the existing account and verify its synced ledger before relying on the new device.

## Brand resources

`PocketPeek/Resources/Assets.xcassets` contains an opaque 1024px app icon rendered directly from `brand/store-icon.svg`, a vector `PocketMark` from `brand/logo-mark.svg`, the transparent Folded Pocket symbol and outlined wordmark from the canonical brand SVGs, and 20 template PDF icons named `PocketAdd`, `PocketBudget`, `PocketFood`, etc. Geometry and colors are unchanged. The app icon leaves corner clipping to iOS.

The vector sources in the repository's `brand/` directory remain the source of truth. CairoSVG 2.9.1 produced the PDFs and app-icon rendering; Pillow 12.3.0 converted the opaque app icon to RGB. Rendering these assets does not redesign the app UI.

## Ledger and entry flows

Transactions shows the selected month's remaining balance (carried over + income − spending), spending trend or category totals, and dated entries. Tap the balance for its breakdown and the search icon for the complete ledger. Transactions and Budgets share a New entry action for receipt scanning, Burmese voice, typing, or direct income. Regular-width iPads show the ledger or budget alongside the selected detail. Settings keeps its controls in one scroll.

The English interface uses Schibsted Grotesk from [Google Fonts](https://github.com/google/fonts/tree/main/ofl/schibstedgrotesk). Its SIL Open Font License is bundled with the font. Burmese uses Padauk. Large text, dark appearance and Myanmar numerals follow the app and system settings.

## Simulator fixtures

Launch a Debug build with `-demo -prototype` for isolated local sample data. Add `-design-lab -overview-data worst` for long names and large amounts. Other fixture values are `empty`, `one` and `thousand`. Add `-receipt-fixture` for a mismatched receipt or `-onboarding-fixture` for first-run setup. Release builds exclude demo launch paths. The optional model pack, camera and payment recognition require separate hardware checks.
