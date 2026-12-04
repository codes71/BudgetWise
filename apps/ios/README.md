# Pocket Peek for iPhone and iPad

The iOS 17+ app opens to account setup or the signed-in Home and Budgets tabs. The new-entry button opens the manual editor, where the microphone and camera open voice entry and receipt scanning. Settings opens from the gear on either tab.

## Open and build

Requirements: full Xcode with an iOS Simulator SDK, Ruby and `xcodeproj` 1.28.1. The Ruby generator is the source of truth for project membership. It discovers app Swift and Objective-C++ sources, includes the app icon, privacy manifest and license resources, and excludes portable voice test fixtures from the app. Regenerate after adding or removing a source or resource.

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
No API secrets or account credentials are embedded in the project. The account service stores bearer tokens in Keychain.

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

## On-device services

The app initializes the local account store at launch, resumes sync for signed-in accounts, and handles background voice-model downloads. The device keeps its ledger, credentials, preferences, reminders, and drafts across app updates.

For simulator checks, launch a Debug build with `-demo -design-lab` to use a separate fixture ledger that makes no server calls. Add `-ui-screen <name>` to open a specific screen from the [debug gallery](PocketPeek/UI/Debug/DebugGallery.swift). For device checks, see the [native voice details and license notices](PocketPeek/Voice/README.md).
