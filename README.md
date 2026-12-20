# PACT — Personal Archive & Collaboration Tool

PACT is a local-first Android and Windows app for notes and photos. It stores your archive on your device and can sync with another approved PACT device over reachable Wi-Fi or a hotspot. [PACT Web](https://pact-web-preview.suvra-stg.workers.dev) is a separate browser preview with an explicit approval flow.

**For judges:** Start with the [product roadmap](docs/ROADMAP.md) for the vision and next milestones, then check [current evidence and limitations](docs/STATUS.md) before trying the [v16.3 release](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v16.3.0-preview.1). Planned features are clearly separated from this experimental build.

## Download the experimental v16.3 preview

Get the [v16.3.0 public prerelease](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v16.3.0-preview.1):

- **Android:** `PACT-Android-v16.3.0-preview.1-signed.apk` (`16.3.0+42`). The original PACT signing certificate and increased versionCode support updating an existing signed PACT installation. Install over the existing app; do not uninstall or clear data if an update fails.
- **Windows:** `PACT-Windows-v16.3.0-preview.1-unsigned.zip`. Extract the whole ZIP, then open `pact.exe`. It is **unsigned** and Windows Smart App Control or company policy may block it. A trusted Store-certified MSIX is still pending. A batch launcher or local self-signature does not solve that block.
- **Integrity:** compare downloaded files with `SHA256SUMS.txt` in the release.

Use disposable content for testing. Real device acceptance for camera/OCR, photo enhancement, in-place Android update, sync and Windows installation is pending. This is an experimental competition preview, not a certified Store release.

## What is in this version

- Local notes with folders and unique titles, plus photos visible in Notes and Photos.
- Android photo capture, text scan from an opened photo, editing and enhancement controls, and an encrypted notes-and-photos backup.
- Device pairing with a code and safety-code check; explicit sync and verification over the local network.
- An optional PACT Web browser preview with owner-approved access scope.
- Light, dark and additional themes; first-run guide and Help.

The older To-Do navigation was removed in v16.3; existing stored task data was not migrated into notes. The Windows ZIP is not code signed. See [roadmap](docs/ROADMAP.md), [release details](ops/release/V16_3_PREVIEW.md), [known status](docs/STATUS.md), [architecture](docs/ARCHITECTURE.md), [testing](docs/TESTING.md), and [security policy](SECURITY.md). PACT is all rights reserved; source is visible for competition review, with no open-source reuse license.

## Build from source

Flutter 3.50.0 and Java 17 are used for the app. From `app/`, run `flutter pub get`, `flutter analyze`, and `flutter test --concurrency=1`. The signed Android release requires a protected key that is not in this repository. The PACT Web Worker is in `web/`; run `npm ci` and `npm test` there.

Local v16.3 Android and Windows release builds and Flutter analysis passed. The second Linux full test run passed 154 of 158 tests; About, folder navigation, missing-photo display and a phone-to-phone network test remain open. Public CI passed Windows packaging and Web, while Android failed three Flutter tests. Private CI was denied runners before steps. Release notes and the checksum file identify the exact artifacts; physical testing is still open.
