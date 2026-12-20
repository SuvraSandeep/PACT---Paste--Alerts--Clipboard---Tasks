# Releases and installation

The current public build is [PACT v16.3.0-preview.1](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v16.3.0-preview.1), an experimental Android and Windows preview. [Older releases](RELEASE_HISTORY.md) remain available as archives. Check the [current status](STATUS.md) before testing.

## Android

Download `PACT-Android-v16.3.0-preview.1-signed.apk` and `SHA256SUMS.txt`. The APK has package `io.github.suvrasandeep.pact`, versionCode `42`, versionName `16.3.0`, and PACT's established direct-install signing certificate. Install **over** an existing signed PACT app. If installation reports a conflict, stop and report the exact message; do not uninstall or clear app data when it contains notes you need.

Test with disposable material. In Notes or Photos, use **Take photo**, open the saved photo, then try **Scan for text** and **Enhance**. Review any extracted text before saving. The owner's physical OCR check currently reports “Text detection is unavailable”; this remains open. The earlier top-level Play-services document scanner was removed from the v16.3 flow.

## Windows

Download `PACT-Windows-v16.3.0-preview.1-unsigned.zip` and extract **all** files before opening `pact.exe`. The ZIP is **unsigned**. Windows Smart App Control or company policy may block it; a batch launcher or local self-signature does not establish trust. The Store-certified MSIX has not been submitted and signed yet. Do not weaken device security for this preview.

## Browser

[PACT Web](https://pact-web-preview.suvra-stg.workers.dev) is a separate optional internet preview. Open it in a modern browser and follow the PACT device's QR/code flow. Compare the full safety code and review the requested access before approval. Physical pairing, scope, reconnect and revoke acceptance remain pending; use fake data.

## Verify downloads

The release contains `SHA256SUMS.txt`. The published SHA-256 values are:

| Asset | SHA-256 |
| --- | --- |
| Signed Android APK | `e78ab853f10a67b898592c17494279bc548a0fa58422e5509a4a672771836b64` |
| Unsigned Windows ZIP | `229c05bf7ca32fab58d2cd4c0d43f8f90d43e9c75e4bd2ac0b35572dc59cd4dd` |

On Windows, `Get-FileHash -Algorithm SHA256 -LiteralPath '<downloaded file>'` prints a value to compare with the table. [Testing](TESTING.md) · [Status](STATUS.md) · [Roadmap](ROADMAP.md).