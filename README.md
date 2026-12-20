# PACT — Personal Archive & Collaboration Tool

PACT helps you keep notes and photos on your own device and move approved items between an Android phone, a Windows computer and an optional browser session. Local saving works offline. Installed devices can sync over reachable Wi-Fi or a hotspot; the browser preview uses a separate internet relay.

**For judges:** Read the [product roadmap](docs/ROADMAP.md), [current evidence and limitations](docs/STATUS.md), and [installation guide](docs/RELEASES.md). Current and planned features are kept separate.

## Experimental v16.4 preview

Download the [v16.4.0 prerelease](https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/releases/tag/v16.4.0-preview.1):

- **Android:** `PACT-Android-v16.4.0-preview.1-signed.apk` (`16.4.0+43`). It uses the established signing certificate and a higher versionCode. Install over the previous signed app; if Android reports a conflict, stop rather than uninstalling or clearing data.
- **Windows:** `PACT-Windows-v16.4.0-preview.1-unsigned.zip`. Extract the full ZIP before opening `pact.exe`. It is unsigned and may be blocked by Smart App Control or company policy. A Store-certified package is still pending.
- **Integrity:** Compare downloads with the release's `SHA256SUMS.txt`.

The preview includes local notes with titles and folders, photo capture and editing, an encrypted notes-and-photos backup, device pairing and explicit local sync, themes and Help. [PACT Web](https://pact-web-preview.suvra-stg.workers.dev) offers an approved browser session, a first-visit About guide, and Android/Windows download links and QR codes. Use disposable content until physical device acceptance is complete.

## Verification

Flutter formatting and analysis passed. The signed Android APK and unsigned Windows EXE ZIP compiled locally. The PACT Web suite passed 22/22 tests and the Worker bundled. The Linux Flutter suite passed 163/164 tests; the local Noise pairing test failed again on a focused rerun. Phone testing of the signed APK's OCR, retained data after updating, sync and protected Windows installation remains open. See [status](docs/STATUS.md) and [release details](ops/release/V16_4_PREVIEW.md).

## Build from source

The [Flutter app](app/) uses Flutter 3.50.0 and Java 17 for Android and Windows. From `app/`, run `flutter pub get`, `flutter analyze`, and `flutter test --concurrency=1`. A direct-install release APK requires a protected signing key outside this repo; a debug APK will not update a signed install. The [browser Worker](web/) uses `npm ci` and `npm test`. Source is visible for competition review; all rights are reserved and no open-source reuse license is granted.