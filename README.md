# Typewriter for iOS (AltStore / SideStore / Sideloadly)

Native Swift clone of **Typewriter v1.0.0** built for iPhone & iPad (`iOS 16.0+`) with zero third-party dependencies:

- **Main App (`TypewriterApp`)**: SwiftUI Companion Studio with a 2-step iOS setup guide, live typing sandbox, `Classic | Crystal | Blueprint` view switcher, `0.25×` Slow-Mo toggle, and synced sound/haptics/typing preferences.
- **System Keyboard Extension (`TypewriterKeyboard`)**: Lightweight native UIKit + CoreGraphics `UIInputViewController` (~12–18 MB RAM, safely under iOS's strict keyboard-extension memory limit) featuring:
  - 32-key mechanical deck (`ABC`, `123`, `#+=`, Shift / Caps Lock) with 17 steel lever bars & twin 12-turn Spacebar coil springs
  - **Classic**, **Crystal X-Ray**, and **Blueprint** live views + **0.25× Slow-Mo**
  - All 7 original sampled mechanical WAV strike files (`.ambient` mixing so music never pauses) + Off / Crisp / Heavy haptics
  - 4,770-word offline predictive text (`en_common.txt`), autocorrect on Space with Backspace undo, double-space period, and auto-capitalization
  - Spacebar horizontal cursor trackpad, swipe-left Backspace word delete, Backspace key repeat, and long-press accents
  - Quick Studio Menu (`⊞`), Emoji drawer, and 15-item Clipboard history drawer

> **Note:** Native iOS `.ipa` files must be compiled on macOS/Xcode. Push this repo (or fork it) to GitHub and run the **Build iOS IPA (AltStore / Sideloadly)** Actions workflow to download `Typewriter-v1.0.0-ios-unsigned.ipa`.

## Sideloading on iPhone

### Option A — Sideloadly (Windows or macOS)
1. Download **`Typewriter-v1.0.0-ios-unsigned.ipa`** from GitHub Actions artifacts.
2. Plug your iPhone into your computer and open **Sideloadly**.
3. Drag `Typewriter-v1.0.0-ios-unsigned.ipa` into Sideloadly, enter your Apple ID, and click **Start**.
4. On iPhone: **Settings → General → VPN & Device Management** → trust your developer certificate.
5. (iOS 16+) Enable **Settings → Privacy & Security → Developer Mode** if prompted.

### Option B — AltStore / SideStore
1. Download **`Typewriter-v1.0.0-ios-unsigned.ipa`** onto your iPhone.
2. Open **AltStore** (or **SideStore**) → **My Apps → `+`** → select the `.ipa`.
3. When prompted about app extensions (plugins), choose **Keep App Extensions** so the `TypewriterKeyboard` extension is signed and installed along with the companion app.

## Enable the System Keyboard on iPhone
1. Open **Settings → General → Keyboard → Keyboards → Add New Keyboard... → Typewriter**.
2. Tap **Typewriter** and turn on **Allow Full Access** *(required by iOS for WAV strike audio, haptics, and clipboard history; typing, visual lever animations, and 4,770-word offline predictions always stay 100% on-device with zero telemetry).*
3. Switch to **Typewriter** using the Globe (`🌐`) key in any app.

## Local Build on macOS (Optional)
```bash
brew install xcodegen
cd ios
xcodegen generate
open Typewriter.xcodeproj
```
Select your Team under **Signing & Capabilities** for both `TypewriterApp` and `TypewriterKeyboard`, then run on your iPhone.
