# Bindaas Bro Player — iOS Mobile (SwiftUI + AVPlayer)

Native iPhone & iPad companion app matching the Android TV / Mobile **Bindaas Bro Player** obsidian-gold Glassico aesthetic, backend API (`broplayer.online`), licensing, and feature set.

## What's Included
- **Pure-Foundation Core (`Sources/BindaasBroPlayerCore/`)**: Zero-dependency Swift module for models, M3U/M3U_Plus parser, Xtream URL extractor, deterministic MAC/6-digit key crypto, IST time helper, parental regex filter (including `Adult Swim` exemption), JSON storage with verified-expiry merge protection, strict-TLS `PanelApiClient`, and `IptvRepository` (EPG, VOD/Series rich details, Wikipedia cast portraits, catchup URL builder).
- **Native SwiftUI App (`BindaasBroPlayer/`)**:
  - **Keychain-bound Identity (`DeviceIdentityManager.swift`)**: Persists deterministic device seed in the iOS Keychain (`AfterFirstUnlockThisDeviceOnly`, non-syncable) so MAC & 6-digit Device Key survive reinstalls on the same iPhone/iPad.
  - **Adaptive Portrait & Landscape UI**: Works on iPhone portrait, iPhone landscape, and iPad with safe-area support (Dynamic Island / notch).
  - **AVPlayer Streaming Engine (`PlayerEngine.swift`)**: Native HLS (`.m3u8`) / MP4 / MOV / M4V playback with OTTPlayer/custom HTTP headers, automatic `.ts` ↔ `.m3u8` fallback, continuous Live TV preview ↔ fullscreen handoff, Picture-in-Picture (`AVPictureInPictureController`), AirPlay (`AVRoutePickerView`), Audio/Subtitle/Bitrate track pickers, brightness (left swipe) & volume (right swipe) gestures, and gold **NO SIGNAL** overlay.
  - **External Player Handoff**: Supports opening `.ts`, `.mkv`, `.avi`, `rtmp://`, `rtsp://` streams directly in **VLC for Mobile**, **Infuse**, or **Outplayer**.
  - **Background Offline Downloads (`DownloadManager.swift`)**: Uses `URLSessionConfiguration.background` and stores files under `Documents/BindaasBroPlayer/` (visible in the iOS **Files** app via `UIFileSharingEnabled`).
  - **Offline QR Code (`QrCodeView.swift`)**: Native `CoreImage.CIQRCodeGenerator` replacing ZXing.
  - **Full Feature Parity**: Bundled `demo_playlist.m3u` onboarding (auto-removed after first real playlist), Glassico Playlist Studio (round profile cards with Connect/Edit/Delete modal, M3U/Xtream/Batch/File `.fileImporter`), 7-day IST Catchup, Live TV drag reordering (`Reorder` mode), Movies/Series sorting/layout/search, VOD/Series rich hero overlays, Episode search & reverse sort, Season/All batch download, Cast gallery & cross-library person search, Parental Control (PIN `0000`, auto-lock 18+, hide 18+, custom category locks), Notifications, Support Contact (Telegram/WhatsApp/Email), and all 20 Settings tiles.

## iOS Platform Differences vs Android
1. **Default Live Stream Format**: Defaults to `.m3u8` (HLS) on iOS because `AVPlayer` decodes HLS natively with hardware acceleration (`.ts` falls back to `.m3u8` automatically, or opens in VLC/Infuse).
2. **Self-Updating**: Android's `ApkUpdateService` (`.apk` sideloading) is prohibited on iOS. `PanelApiClient.fetchLatestIosUpdate()` ignores `.apk` update entries and only surfaces updates if iOS fields (`ios_version_code`, `ios_app_store_url`/`ios_download_url`) are returned by the backend.
3. **No Programmatic App Exit**: Per Apple HIG, the Android `EXIT` tile is replaced with **Sync Cloud**.
4. **TLS Separation**: `PanelApiClient` strictly validates TLS against `https://broplayer.online`, while user-added self-signed HTTPS IPTV panels remain supported via `allowInsecureTls`.
5. **Optional VLCKit Upgrade**: To play raw `.ts` / `.mkv` / `.avi` / `rtmp://` / `rtsp://` *inside* the app without launching VLC for Mobile, add `MobileVLCKit` via CocoaPods or Swift Package Manager and bridge it behind `AvPlayerEngine`.

## Building & Running in Xcode
This macOS workspace currently has Command Line Tools only (no full `Xcode.app`). To run on an iPhone, iPad, or iOS Simulator:

1. Install **Xcode** from the Mac App Store (Xcode 15+ recommended).
2. Switch active developer dir:
   ```bash
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   ```
3. Open the generated project:
   ```bash
   open ios/BindaasBroPlayer.xcodeproj
   ```
   *(You can also regenerate it anytime with `xcodegen generate` using `ios/project.yml`.)*
4. Select your **Team** under **Signing & Capabilities** (or run on Simulator immediately with no signing needed).
5. To build an unsigned `.ipa` for **Sideloadly** / **AltStore**:
   ```bash
   chmod +x ios/build_ipa.sh
   ./ios/build_ipa.sh
   ```
