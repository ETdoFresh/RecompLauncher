# RecompLauncher for iPhone and iPad

This fork shares the upstream phone cards, icons, typography, styles and translations. A small Tauri 2 target uses UIKit to check and open separately installed games. Home and Catalog load the official RecompLauncher project list. The app caches it for an hour and falls back to the last successful copy when offline. Filter by RecompLauncher, iOS · PadMint or original console. A store project opens its website. Play appears for installed PadMint apps.

Open Account, tap Sign in and approve the device on the official website. Return to the launcher to finish. The app stores the session in this device’s Keychain and reads the account’s saved projects into Library. Favorites and recent launches stay local. Sign out removes the local session and requests revocation on the server.

Install a game using [PadMint](https://github.com/chrissotraidis/padmint#readme), then return to the launcher. Library shows apps that register a supported PadMint URL scheme. Games in the same app share a launch target. Setup opens the builder instructions and Game page opens the port repository. Play hands off to the installed app. Signing, game builds and updates run outside this launcher.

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
