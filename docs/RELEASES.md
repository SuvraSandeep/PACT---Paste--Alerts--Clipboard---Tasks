# Releases and installation

> **v16.3.0 experimental preview (20 December 2026):** [Public downloads](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v16.3.0-preview.1) include an original-key-signed Android APK and an unsigned Windows ZIP. See [v16.3 release notes](../ops/release/V16_3_PREVIEW.md). Physical device and Store certification checks remain open. Older instructions below refer to earlier releases.

The newest candidate is **v16.2.0-preview.1**, an **experimental Android prerelease** with physical camera/update acceptance pending. The prior [v16.0.1 preview](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v16.0.1-preview.1) remains archived with its unsigned Windows ZIP. [Older releases](RELEASE_HISTORY.md) are retained as archives.

## Android

Download `PACT-Android-v16.2.0-preview.1-signed.apk`. Its package ID is `io.github.suvrasandeep.pact`, versionCode 41, and it uses the established direct-install signing certificate. Install it **over** an existing signed PACT installation to preserve data. If Android reports a conflict, stop and report the exact error. Do not uninstall or clear app storage. A debug APK uses a different certificate and is not an update. In Notes or Photos, tap **Scan document** for cropping/cleanup and editable Latin OCR, or **Take photo** for a normal image. Test with disposable material; review extracted text before saving.

## Windows

No v16.2 Windows asset is offered. The older [v16.0.1 ZIP](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v16.0.1-preview.1) is **unsigned** and may be blocked by Smart App Control or company policy. The v16.2 Store-identity MSIX compiles locally but remains unsigned; Microsoft Store submission and certification are pending. A self-signed local EXE would not provide trusted Smart App Control distribution. Do not change security settings solely for this preview.

## Browser

[Open PACT Web](https://pact-web-preview.suvra-stg.workers.dev) in a modern browser, then follow the QR/code flow in the phone app's Devices screen. Compare all 12 safety-code digits before approving. The Worker is deployed, but this exact phone/browser session and the access tiers have not passed physical acceptance. Use only fake data while testing.

## Verify the downloads

The release includes `SHA256SUMS.txt`. Expected SHA-256 values:

| Asset | SHA-256 |
| --- | --- |
| Android APK | `6f35063f5c6af7d94d0d1381fe9979cfac032ee0edc4ba3c02a46e337dcf5537` |

On Windows, run `Get-FileHash -Algorithm SHA256 -LiteralPath '.\PACT-Android-v16.2.0-preview.1-signed.apk'` and compare the output. Public source tag and release asset represent the same v16.2 app candidate. Android signing material is excluded from source. See [testing](TESTING.md) and [status](STATUS.md).
