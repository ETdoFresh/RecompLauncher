# RecompLauncher for iPhone and iPad

This fork shares the upstream phone cards, icons, typography, styles and translations. A small Tauri 2 target uses UIKit to check and open separately installed games. Home and Catalog load the official RecompLauncher project list. The app caches it for an hour and falls back to the last successful copy when offline. Filter by RecompLauncher, Web, iOS · PadMint or original console. Play appears for installed PadMint apps and configured web editions.

Open Account, tap Sign in and approve the device on the official website. Return to the launcher to finish. The app stores the session in this device’s Keychain and reads the account’s saved projects into Library. Favorites and recent launches stay local. Sign out removes the local session and requests revocation on the server.

Install a game using [PadMint](https://github.com/chrissotraidis/padmint#readme), then return to the launcher. Library shows apps that register a supported PadMint URL scheme. Games in the same app share a launch target. Setup opens the builder instructions and Game page opens the port repository. Play hands off to the installed app. PadMint handles signing, game builds and updates for these entries.

## Native engines

Set `RL_NATIVE_PLAYERS` to the absolute path of a local JSON file mapping project IDs to framework names, for example `{"example-project":"ExampleEngine"}`. Place the ARM64 framework in `build-iphoneos/ExampleEngine.framework` or `build-iphonesimulator/ExampleEngine.framework` beside that file. The normal build embeds and signs the matching framework. Native entries appear in Ready to Play even when the catalog is unavailable.

Each trusted engine exports `int RLRun(void (*started)(void))` with C linkage. The launcher calls it on the main thread. Call started once the game window is visible. Pump UIKit events during play, handle a return control, release resources and return zero on success. Engines share the host process and must support repeated sessions. A process exit or crash ends the launcher. Use a private save directory and package resources inside the framework. Keep third-party builds and data local.

An engine may also export `void RLPrepare(void *presenter, void (*done)(bool))`. Play calls this optional hook on the main thread with a borrowed UIKit view controller. The engine can present a setup or build screen. After dismissing it, call done exactly once on the main thread with true to launch or false to cancel. Older engines go straight to RLRun. Keep any compiler input inside the signed framework and run compilation off the UI thread.

## Signed source games

On a catalog entry, **Build · iOS** checks the catalog repository’s GitHub release and source tree for a signed `<catalog-id>.rlgame` file. The native launcher verifies its signature, project ID and repository before installation. When the entry is still open, the compiler starts automatically. If the project lacks a package, the launcher reports what it found in the source tree. The scan is a compatibility hint. It cannot determine the dependencies of every build target.

A catalog package includes a signed `repo` string matching the catalog’s owner/repository. Optional `revision` and `versionName` identify the prepared source. The optional `controls` array contains SDL scancode names for touch controls. The same package can ship in the signed app for offline play. The Library shows these packages under their catalog names. Choose Files for older personal packages without repository metadata.

Choose Library → Add .rlgame to import a package from Files. Select the game and tap Play. An imported package with the same ID replaces the previous local copy. Remove deletes the imported copy and compiled cache, keeping saves. A bundled copy with the same ID becomes available again.

Set `RL_SOURCE_PLAYER` to an embedded native engine name and `RL_SOURCE_PACKAGES` to a local directory containing the 32-byte Ed25519 public key `signer.pub` and optional `bundled/<id>.rlgame` files. Keep the private key outside the project. Only sign trusted code because the engine shares the launcher process.

Version 1 uses a 64-byte Ed25519 signature of the following binary property list. Its fields are integer `version` (1), lowercase slug `id`, string `title`, array `sources` of 1–256 preprocessed C data blobs, and dictionary `assets` mapping relative paths to data. The payload limit is 128 MiB. The launcher verifies the package at import and launch. The web view receives display metadata and IDs.

The engine exports `void RLPrepareSource(void *presenter, void *package, void (*done)(bool))`. The second argument is a borrowed NSDictionary with `id`, `title`, `folder`, `count` and `cache`. The staging directory contains numbered units starting at `0.i` and an `assets` directory. The cache path is scoped to the signed package digest and app build. Copy the dictionary before returning, compile off the main thread and call done once on the main thread after dismissal. The files remain available until cancellation or RLRun returns.

## In-app web editions

Choose Library → Web, select a project, then tap Play · Web. The close button returns to the launcher. Each game runs in a separate WKWebView with normal website storage. Games load from their project sites and may ask for original files. Continue Playing records successful page loads.

Set `RL_WEB_PLAYERS` to the absolute path of a local JSON object mapping catalog project IDs to reviewed HTTPS game directories. For example, `{"example-project":"https://example.org/game/"}`. Build with that variable set to include the directory list in the signed app. The default is an empty list. The native player restricts navigation to each configured directory and provides no launcher IPC or account access.

## Build on an Apple Silicon Mac

Install Xcode, XcodeGen, Python 3 and Rust. From the repository root run

```sh
rustup target add aarch64-apple-ios-sim aarch64-apple-ios
ios/build.sh iphonesimulator -destination 'generic/platform=iOS Simulator'
ios/build.sh iphoneos -destination 'generic/platform=iOS' -allowProvisioningUpdates DEVELOPMENT_TEAM=YOUR_TEAM_ID
```

Use a bundle identifier available to your team by passing PRODUCT_BUNDLE_IDENTIFIER on the device build. The script stages assets, generates the Xcode project and links the release Rust library. Install RecompLauncher.app from ios/build/DerivedData/Build/Products/Release-iphoneos using Xcode. Run the script after changing the UI, catalog or Rust source.

## Catalog

The bundled [PadMint library](https://github.com/chrissotraidis/padmint/blob/2a6de0458004f92db7fd526c8491bca6c752d2d4/ios/library.json) is copyright Chris Sotraidis, reproduced under the [MIT license](PadMint-LICENSE). Review changes to library.json before rebuilding. The build generates LSApplicationQueriesSchemes from the same snapshot used by Rust and rejects more than 50 distinct schemes. The app accepts game IDs and a fixed action from the view. Only the bundled catalog supplies game URLs.
