# RecompLauncher for iPhone and iPad

This fork shares the upstream phone cards, icons, typography, styles and translations. A small Tauri 2 target uses UIKit to check and open separately installed games. The iOS catalog, favorites and recent launches are local. Game icons load from PadMint over HTTPS.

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
