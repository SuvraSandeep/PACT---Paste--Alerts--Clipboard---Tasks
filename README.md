# PACT — Paste, Alerts, Clipboard & Tasks

PACT is a local-first Android and Windows notes app. Capture locally, organize into folders and topics, then explicitly sync supported items with your own paired device over the same Wi-Fi or hotspot. This is an active competition preview.

**Public status (18 December 2026):** The curated v12 preview remains the current public source and download. Later development builds are evaluated separately and are not included in this public release. See [release status](docs/STATUS.md) for the checks required before a later public version is recommended.

## Install

Get the matching APK and ZIP from the [v12 public prerelease](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v12.0.0-preview.1). Verify each SHA-256 checksum and read [installation guidance](docs/RELEASES.md). The [release history](docs/RELEASE_HISTORY.md) labels older builds as legacy archives. Android updates install **over** an existing signed PACT app; never uninstall or clear its data to resolve a conflict. The Windows ZIP is unsigned and Smart App Control may block it. Do not weaken Windows protection solely for this preview.

## What v12 does

| Area | Status |
| --- | --- |
| Notes | Create, edit, search, pin, delete; folders/topics; full-window editor; open `.txt` as an editable copy and export. |
| Photos | Import, search and preview JPEG, PNG and WebP up to 25 MiB; explicit owned-device Wi-Fi transfer. No video. |
| Sync | Explicit pairing and **Sync and verify** for supported notes and photos; both apps must be open on reachable local network. |
| Recycle Bin | 30-day recovery copies stay on the deleting device; Bin does not sync. |
| Tasks | Device-local; no task sync or guaranteed reminder delivery. |
| Browser | No browser access to notes in v12. The [QR/relay source preview](web/) is experimental and cannot approve a phone or transfer notes. |

Automated Flutter tests and Android/Windows builds passed for this source. Physical v12 Android update, phone-to-phone photo and two-device photo acceptance are still pending. Use fake notes and disposable photos. PACT is not a credential vault or encrypted-at-rest photo store.

## First sync

1. Install matching versions and connect devices to the same Wi-Fi or hotspot.
2. In **Devices**, make a phone discoverable, find it from the other app and confirm the matching code. Direct IP is a fallback if discovery fails.
3. Create a fake note or import a small photo. Tap **Sync and verify** while both apps remain open. Confirm the result and the item on the other device.

Routers with client isolation and firewalls can block direct connections. See [testing and known limits](docs/TESTING.md).

## Source and checks

The [Flutter app](app/) targets Android and Windows. CI uses Flutter 3.50.0 and Java 17. With Flutter installed:

```sh
cd app
flutter pub get
flutter analyze
flutter test --concurrency=1
```

Public CI builds an Android **debug** APK and Windows technical build; these are not the signed Android release or a trusted Windows installer. Release signing keys stay outside this repository. See [architecture](docs/ARCHITECTURE.md), [changelog](CHANGELOG.md) and [security policy](SECURITY.md).

Source is public for inspection. No open-source reuse license has been granted yet; see [copyright notice](NOTICE.md).
