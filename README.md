# PACT — Personal Archive & Collaboration Tool

PACT is a local-first Android and Windows capture app for notes, photos and To-Do lists. It stores data on the device and supports explicit sync between paired devices on reachable Wi-Fi or a hotspot. A separate PACT Web preview is available for browser sessions.

**Current public candidate: v16.2.0-preview.1 (experimental Android preview).** The v16.0.1 APK hid its camera control in a layout the real app does not show. The new signed Android APK exposes **Scan document**, **Take photo**, and **Open files** in Notes and Photos. Scanning uses document crop/cleanup and an editable Latin OCR draft. Local widget tests, analysis, and the signed APK build passed; physical Android update, camera/OCR, cross-device sync and browser permission flows still need device acceptance. Windows Store signing is pending. [Status and known limits](docs/STATUS.md).

## Get started

1. Download the signed Android APK from the v16.2 public prerelease and compare its SHA-256 hash with the release checksum file. The older [v16.0.1 Windows ZIP](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v16.0.1-preview.1) remains **unsigned** and may be blocked on protected PCs.
2. On Android, install the APK **over** the existing signed PACT app. Do not uninstall or clear data if installation fails; record the error. A Store-certified Windows MSIX is not available yet.
3. Create a disposable note. For local sync, put both devices on reachable Wi-Fi or a hotspot. On one device choose **Show code on this device**; on the other choose **Find my device**. Select its name, enter the six-character short code, compare all 12 safety digits on both, and confirm on both. Use **Sync and verify** while both apps are open; confirm the item appears on both devices.
4. For browser testing, open [PACT Web](https://pact-web-preview.suvra-stg.workers.dev) and follow the phone's Devices flow. Compare the full safety code before approving. This live site has passed reachability checks, but physical browser pairing and access-tier acceptance remain pending.

Use fake notes and disposable photos while testing. Keep real credentials out of the preview Vault pending device and security acceptance. [Detailed installation and test steps](docs/RELEASES.md).

## Candidate features

| Area | Present in v16.2.0 source | Acceptance status |
| --- | --- | --- |
| Notes | Local notes, folders and Topics, collapsed by default; full-window editing and `.txt` open/export | Focused UI tests passed before the Gradle-only build fixes; physical navigation pending. The field still says “Topic (Note name),” not Title |
| To-Do | Separate section with per-line completion | Automated tests passed; physical test pending |
| Photos and camera | Import/attach photos; Android Notes/Photos show Scan document, Take photo, Open files; editable Latin OCR draft | Original-key signed APK and shell-layout regression passed; camera/scanner/OCR physical test pending. Photos still shows photo-bearing note cards as well as photos |
| Device sync | Automatic nearby search from Find my device, short-code and safety-code confirmation, explicit Sync and verify | Two-device v16.2 acceptance pending; network isolation/firewalls can block discovery; full-link/manual-address fallback available |
| Help | Skippable first-run tour, contextual section help after Settings, replayable guides | Widget tests passed; phone and Windows usability test pending |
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

For Web checks, run `npm ci` and `npm test` in `web/`. Android release signing uses a protected key outside this repository; a locally built debug APK will not update a signed PACT installation. The public v16.2 runtime app source matches the locally built private release source; the public app README differs, and one About test has a formatting-only change for CI. Web source is unchanged from v15.6. Public documentation and one repository-specific Web test use curated wording. See [architecture](docs/ARCHITECTURE.md), [testing](docs/TESTING.md), [release history](docs/RELEASE_HISTORY.md), [security policy](SECURITY.md) and [copyright notice](NOTICE.md). Source is visible for inspection; no open-source reuse license is granted.
