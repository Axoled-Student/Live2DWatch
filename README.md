# Live2D Watch

Interactive Live2D Cubism 3/4/5 companion app for **Apple Watch** (watchOS 10+, including Apple Watch Ultra 1 `arm64_32` and Series 9+/Ultra 2 `arm64`) and **iPhone** (iOS 17+).

## Features
- **Real Live2D Cubism 3/4/5 Runtime on watchOS & iOS**: Powered by a pure-Rust [Mocari](https://github.com/Eatgrapes/Mocari) (MIT) core (`RustCore/`) with full clipping masks, Normal/Additive/Multiplicative blending, physics (`physics3.json`), pose fading (`pose3.json`), expressions (`exp3.json`), and motions (`motion3.json`).
- **Rich Interactions**:
  - Touch & drag look-at (eyes, head, and upper body follow your finger)
  - **Head-pat detection** (rub upper area -> happy squint, blush, head sway, floating hearts, haptics)
  - **Tap / poke** (spring bounce, blink, hit-area/random motion, sparkle particles, haptics)
  - **Digital Crown zoom** on Apple Watch + double-tap reset
  - **Wrist tilt & shake physics** via `CoreMotion` (`CMMotionManager`)
  - Built-in procedural moods (Normal, Happy, Blush, Surprised, Wink, Sleepy) + model-specific expressions & motions
  - OLED Black, Midnight Aura, Sakura Dream, Deep Ocean, and Starry Night themes + optional minimal Watch clock overlay
- **Import Models Online or Locally** (no copyrighted characters bundled):
  - Search public Live2D repositories on GitHub
  - Paste any `.zip`, GitHub repository, or `.model3.json` URL (auto-converts GitHub blob URLs to raw)
  - Import `.zip` archives from iPhone Files
  - One-tap online fetch of Live2D official sample models (`Live2D/CubismWebSamples`, Live2D Free Material License)
  - Automatic texture downscaling & WatchConnectivity transfer so models run smoothly within Apple Watch memory limits

## Building
1. Build the Rust XCFramework:
   ```bash
   ./RustCore/build_xcframework.sh
   ```
2. Generate the Xcode project:
   ```bash
   xcodegen generate
   ```
3. Build for iOS + embedded watchOS app:
   ```bash
   xcodebuild build -project Live2DWatch.xcodeproj -scheme Live2DWatch -configuration Debug -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
   ```
