# Releases and installation

The newest candidate is **[v16.2.0-preview.1](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v16.2.0-preview.1)**, an experimental Android and Windows preview with physical acceptance pending. [Older releases](RELEASE_HISTORY.md) are retained as archives.

## Android

Download `PACT-Android-v16.2.0-preview.1-signed.apk`. Its package ID is `io.github.suvrasandeep.pact`, versionCode 41, and it uses the established direct-install signing certificate. Install it **over** an existing signed PACT installation to preserve data. If Android reports a conflict, stop and report the exact error. Do not uninstall or clear app storage. A debug APK uses a different certificate and is not an update. In Notes or Photos, tap **Scan document** for cropping/cleanup and editable Latin OCR, or **Take photo** for a normal image. Test with disposable material; review extracted text before saving.

## Windows

Download `PACT-Windows-v16.2.0-preview.1-unsigned.zip` from the v16.2 release. Extract **the entire ZIP** to one folder and open `pact.exe` there; keep `data/` and the DLLs beside it. This is a portable **unsigned** x64 preview, not a trusted installer. Smart App Control or company policy may block it; do not change security settings solely for this preview. The x64 Store-identity MSIX is validated in a Microsoft Store draft, but certification and trusted installation are pending. Store certification signs the MSIX, not this EXE. Android document scanning and OCR are not present on Windows.

## Browser

[Open PACT Web](https://pact-web-preview.suvra-stg.workers.dev) in a modern browser, then follow the QR/code flow in the phone app's Devices screen. Compare all 12 safety-code digits before approving. The Worker is deployed, but this exact phone/browser session and the access tiers have not passed physical acceptance. Use only fake data while testing.

## Verify the downloads

The release includes `SHA256SUMS.txt`. Expected SHA-256 values:

| Asset | SHA-256 |
| --- | --- |
| Android APK | `6f35063f5c6af7d94d0d1381fe9979cfac032ee0edc4ba3c02a46e337dcf5537` |
| Windows x64 ZIP (unsigned) | `1354a9bb1ae66ff9d1fd1048835aada58ff0504d280ff3cfc3f9bd0eacaf73e2` |

On Windows, run `Get-FileHash -Algorithm SHA256 -LiteralPath '.\PACT-Android-v16.2.0-preview.1-signed.apk'` or use the Windows ZIP filename, then compare the output. Public source tag and release assets represent the same v16.2 app candidate. Android signing material is excluded from source. See [testing](TESTING.md) and [status](STATUS.md).
