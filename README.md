# PACT — Paste, Alerts, Clipboard & Tasks

PACT is a local-first Android and Windows capture app for notes, photos and To-Do lists. It stores data on the device and supports explicit sync between paired devices on reachable Wi-Fi or a hotspot. A separate PACT Web preview is available for browser sessions.

**Current public candidate: [v15.5.0-preview.1](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v15.5.0-preview.1).** This is an experimental prerelease. Automated checks and local builds passed; physical Android update, cross-device sync and browser permission flows have not been accepted on devices for this version. [Status and known limits](docs/STATUS.md).

## Get started

1. Download the signed Android APK or the **unsigned** Windows ZIP from the [v15.5 public prerelease](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v15.5.0-preview.1). Compare the SHA-256 hash with `SHA256SUMS.txt`.
2. On Android, install the APK **over** the existing signed PACT app. Do not uninstall or clear data if installation fails; record the error. On Windows, extract the complete ZIP before launching `pact.exe`. Protected PCs may block this unsigned test build.
3. Create a disposable note. For local sync, pair two devices on reachable Wi-Fi, compare the displayed code, then use **Sync and verify**. Both apps should be open. Confirm the item appears on both devices.
4. For browser testing, open [PACT Web](https://pact-web-preview.suvra-stg.workers.dev) and follow the phone's Devices flow. Compare the full safety code before approving. This live site has passed reachability checks, but physical browser pairing and access-tier acceptance remain pending.

Use fake notes and disposable photos while testing. Keep real credentials out of the preview Vault pending device and security acceptance. [Detailed installation and test steps](docs/RELEASES.md).

## Candidate features

| Area | Present in v15.5 source | Acceptance status |
| --- | --- | --- |
| Notes | Local notes, folders and a field labelled “Topic (Note name)”; full-window editing and `.txt` open/export | Automated checks passed; current label/hierarchy differs from the requested simple Folder + Title model |
| To-Do | Separate section with per-line completion | Automated tests passed; physical test pending |
| Photos | Import and note attachments, local transfer support | Photos screen currently shows photo-bearing note cards as well as photos; photos-only design remains open |
| Device sync | Pairing and explicit Sync and verify on local network | Two-device v15.5 acceptance pending; network isolation/firewalls can block it |
| PACT Web | Live Worker, QR session flow and selectable access modes | Deployment verified; phone/browser approval, refresh, review and revoke pending physical acceptance |
| Vault, clipboard and NFC | Preview paths in the source | Security/device acceptance pending; use only fake data |

Recycle Bin recovery copies stay on the device and expire after 30 days; they do not sync. Browser sessions require internet, and local device sync requires reachable Wi-Fi. PACT does not promise background sync, guaranteed reminders or trusted Windows installation.

## Build from source

The [Flutter app](app/) targets Android and Windows. The [Web Worker](web/) runs on Cloudflare Workers. CI pins Flutter 3.50.0 and Java 17. With the toolchain installed:

```sh
cd app
flutter pub get
flutter analyze
flutter test --concurrency=1
```

For Web checks, run `npm ci` and `npm test` in `web/`. Android release signing uses a protected key outside this repository; a locally built debug APK will not update a signed PACT installation. The public production app and Web code matches the v15.5 release source; public documentation and one repository-specific test use curated wording. See [architecture](docs/ARCHITECTURE.md), [testing](docs/TESTING.md), [release history](docs/RELEASE_HISTORY.md), [security policy](SECURITY.md) and [copyright notice](NOTICE.md). Source is visible for inspection; no open-source reuse license is granted.
