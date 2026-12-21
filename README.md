# PACT — Personal Archive & Collaboration Tool

PACT helps you keep notes and photos on your own device and move approved items between an Android phone, a Windows computer and an optional browser session. Local saving works offline. Installed devices can sync over reachable Wi-Fi or a hotspot; the browser preview uses a separate internet relay.

**For judges:** Try [PACT Web](https://pact-web-preview.suvra-stg.workers.dev) directly (includes the project overview and Android/Windows download buttons), and read the [product roadmap](docs/ROADMAP.md), [current evidence and limitations](docs/STATUS.md), and [installation guide](docs/RELEASES.md). Current and planned features are kept separate.

## Experimental v16.6 preview

Download the [v16.6.0 prerelease](https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/releases/tag/v16.6.0-preview.1):

- **Android:** `PACT-Android-v16.6.0-preview.1-signed.apk` (`16.6.0+45`). It uses the established signing certificate and a higher `versionCode`. Install over the previous signed app; if Android reports a conflict, stop rather than uninstalling or clearing data.
- **Windows:** `PACT-Windows-v16.6.0-preview.1-unsigned.zip`. Extract the full ZIP before opening `pact.exe`. It is unsigned and may be blocked by Smart App Control or company policy. A Store-certified package is still pending.
- **Integrity:** Compare downloads with the release's `SHA256SUMS.txt`.

The v16.6 preview places editable note names at the top of every note (with clean automatic defaults), updates [PACT Web](https://pact-web-preview.suvra-stg.workers.dev) with the PACT logo/full form, first-visit explanation + direct APK/EXE download links, an app-matched workspace UI adapted to each approved permission level (`Read-only`, `Review & Save`, `Admin`, `Clipboard only`), full About showcase synced from app sources, and clipboard-to-phone delivery receipts, alongside local notes with folders, photo capture/OCR, encrypted notes-and-photos backup, and device-to-device local sync. Use disposable content until physical device acceptance is complete.

## Verification

Flutter formatting and analysis passed. The signed Android APK and unsigned Windows EXE ZIP (`--no-tree-shake-icons` on local build) compiled locally. The PACT Web suite passed `28/28` tests, Worker bundling and local `workerd` E2EE smoke test passed. The Linux Flutter suite passed `168/169` tests (`test/phone_to_phone_sync_test.dart` passed on focused rerun after hitting the transient WSL Noise timing issue in the full suite). Phone testing of the signed APK's OCR, retained data after updating, sync, browser workspace/clipboard receipts, and protected Windows installation remains open. See [status](docs/STATUS.md) and [release details](ops/release/V16_6_PREVIEW.md).

## Build from source

The [Flutter app](app/) uses Flutter 3.50.0 and Java 17 for Android and Windows. From `app/`, run `flutter pub get`, `flutter analyze`, and `flutter test --concurrency=1`. A direct-install release APK requires a protected signing key outside this repo; a debug APK will not update a signed install. The [browser Worker](web/) uses `npm ci` and `npm test`. Source is visible for competition review; all rights are reserved and no open-source reuse license is granted.
