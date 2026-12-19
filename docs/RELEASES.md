# Releases and installation

The newest candidate is [v15.6.0-preview.1](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v15.6.0-preview.1). It is a **prerelease**, with physical acceptance pending. [Older releases](RELEASE_HISTORY.md) are retained as archives.

## Android

Download `PACT-Android-15.6.0-preview.1.apk`. Its package ID is `io.github.suvrasandeep.pact`, versionCode 37, and it uses the established direct-install signing certificate. Install it **over** an existing signed PACT installation to preserve data. If Android reports a conflict, stop and report the exact error. Do not uninstall or clear app storage. A debug APK uses a different certificate and is not an update.

## Windows

Download `PACT-Windows-15.6.0-preview.1-unsigned.zip` and extract the entire archive into one folder. Run `pact.exe` with its DLLs and `data` folder alongside it. This ZIP is **unsigned**. Smart App Control or company policy may block it; there is no trusted installer yet. Do not change security settings solely for this preview.

## Browser

[Open PACT Web](https://pact-web-preview.suvra-stg.workers.dev) in a modern browser, then follow the QR/code flow in the phone app's Devices screen. Compare all 12 safety-code digits before approving. The Worker is deployed, but this exact phone/browser session and the access tiers have not passed physical acceptance. Use only fake data while testing.

## Verify the downloads

The release includes `SHA256SUMS.txt`. Expected SHA-256 values:

| Asset | SHA-256 |
| --- | --- |
| Android APK | `b9832fbde61764efb48f17762d5e75d8b75ebfc1780ba076d6c0459c768c97b0` |
| Windows ZIP | `f3732f8cd531185e05654ac7150b3d7187c6c98dff29c83c7bb361492152a748` |

On Windows, run `Get-FileHash -Algorithm SHA256 -LiteralPath '.\PACT-Android-15.6.0-preview.1.apk'` and compare the output. Public source tag and release assets represent the same v15.6 app candidate. Android signing material is excluded from source. See [testing](TESTING.md) and [status](STATUS.md).
