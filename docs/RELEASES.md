# Releases and installation

The newest candidate is [v16.0.1-preview.1](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v16.0.1-preview.1). It is an **experimental prerelease**, with physical acceptance pending. [Older releases](RELEASE_HISTORY.md) are retained as archives.

## Android

Download `PACT-Android-v16.0.1-preview.1-signed.apk`. Its package ID is `io.github.suvrasandeep.pact`, versionCode 39, and it uses the established direct-install signing certificate. Install it **over** an existing signed PACT installation to preserve data. If Android reports a conflict, stop and report the exact error. Do not uninstall or clear app storage. A debug APK uses a different certificate and is not an update. On Android, test the new Camera action in Notes/Photos with disposable images; review extracted text before saving.

## Windows

Download `PACT-Windows-v16.0.1-preview.1-unsigned.zip` and extract the entire archive into one folder. Run `pact.exe` with its DLLs and `data` folder alongside it. This ZIP is **unsigned**. Smart App Control or company policy may block it; there is no trusted installer yet. Do not change security settings solely for this preview. The registered Store product and locally built MSIX are still awaiting submission and certification.

## Browser

[Open PACT Web](https://pact-web-preview.suvra-stg.workers.dev) in a modern browser, then follow the QR/code flow in the phone app's Devices screen. Compare all 12 safety-code digits before approving. The Worker is deployed, but this exact phone/browser session and the access tiers have not passed physical acceptance. Use only fake data while testing.

## Verify the downloads

The release includes `SHA256SUMS.txt`. Expected SHA-256 values:

| Asset | SHA-256 |
| --- | --- |
| Android APK | `cf60f337f8d5ec43d15e04bf7a20364cfb92db160e01960b7b8f73528607ac49` |
| Windows ZIP | `e086410ce9315fdcab4997364406c48dc27e20f3a2de20e06b24558bb5e602a9` |

On Windows, run `Get-FileHash -Algorithm SHA256 -LiteralPath '.\PACT-Android-v16.0.1-preview.1-signed.apk'` and compare the output. Public source tag and release assets represent the same v16.0.1 app candidate. Android signing material is excluded from source. See [testing](TESTING.md) and [status](STATUS.md).
