# Bindaas Bro Player — Android TV & Mobile (Jetpack Compose)

Luxury obsidian-gold IPTV media player for Android TV (Leanback D-Pad) and Android phones/tablets built with Kotlin, Jetpack Compose, and Media3 ExoPlayer.

## Key Features
- **Hardware-bound MAC & 6-digit Device Key**: Deterministic MAC + Device Key persists across reinstalls on the same device (`DeviceIdentityManager.kt`).
- **7-Day Free Trial + Portal / Reseller Activation**: Enforces trial and paid plans (`1m`, `3m`, `6m`, `1y`, `lifetime`) synced with the PHP/MySQL backend.
- **QR Auto-Login & Unlimited Cloud Playlists**: Scan or tap the QR code inside Playlist Studio to sign directly into the web portal; playlists added in either the app or portal stay in sync.
- **Demo Playlist Onboarding**: First-time installs load a built-in verified demo playlist and auto-remove it after the first real playlist is added.
- **Edit Playlists & Expiry Persistence**: Full M3U / Xtream edit support pre-populating host/username/password/URL, preserving verified Xtream expiry dates across restarts.
- **In-App OTA Updater**: Automatically checks `app/version` on startup and in **Settings -> Check App Update**, downloads the APK with live progress, and triggers Android package installation via `FileProvider`.

## Backend Setup (PHP + MySQL)
See the CMS/Panel repository README for full cPanel/MySQL database creation, `schema.sql`, `config.php`, and deployment instructions.
Update the panel API endpoint in:
- `app/src/main/java/com/bindaas/broplayer/data/PanelApiClient.kt` (`BASE_API`)

## Building the Release APK
1. Install JDK 17+ / Android Studio JBR and Android SDK (API 36+).
2. Configure signing credentials in `app/build.gradle.kts` for Play Store / production distribution.
3. Build via Gradle:
   ```bash
   ./gradlew assembleRelease
   ```
   Output APK: `app/build/outputs/apk/release/app-release.apk`

## iOS Mobile Companion (`ios/`)
A native SwiftUI + AVPlayer iPhone & iPad app lives in [`ios/`](ios/README.md), sharing the same obsidian-gold Glassico UI, `broplayer.online` backend API, Keychain-persisted MAC/Device Key identity, QR auto-login, parental controls, 7-day IST catchup, and background offline downloads.
- Open `ios/BindaasBroPlayer.xcodeproj` in Xcode 15+ (requires full Xcode on macOS).
- Run `ios/build_ipa.sh` to export an unsigned `.ipa` for Sideloadly / AltStore.
- Pure-Foundation core logic lives in `ios/Sources/BindaasBroPlayerCore/` (`Package.swift`).
