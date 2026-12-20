# Releases and installation

The latest [PACT v16.4.0-preview.1](https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/releases/tag/v16.4.0-preview.1) is an experimental Android and Windows preview. [Older releases](RELEASE_HISTORY.md) remain archived. Check [current status](STATUS.md) first.

## Android

Download `PACT-Android-v16.4.0-preview.1-signed.apk` and `SHA256SUMS.txt`. Its package ID is `io.github.suvrasandeep.pact`, versionCode `43`, and versionName `16.4.0`. Install over an existing signed PACT app. If installation fails, do not uninstall or clear app data; report the exact error. Test Take photo, opening the photo and Scan for text with disposable content. The signed release OCR change still needs a phone test.

## Windows

Download `PACT-Windows-v16.4.0-preview.1-unsigned.zip`. Extract every file, then open `pact.exe`. This preview is unsigned; Smart App Control or company policy may block it. A trusted Store-certified MSIX is still pending. Do not change device security settings solely for this test.

## Browser

The [PACT Web preview](https://pact-web-preview.suvra-stg.workers.dev) offers an About guide and Android/Windows download QR codes after deployment. To use a browser session, open PACT on an installed device, select Devices → PACT Web, scan the browser QR or enter its code, compare the full safety code and approve the requested scope. Physical approval/reconnect/revoke acceptance remains pending.

## Verify downloads

| Asset | SHA-256 |
| --- | --- |
| Signed Android APK | `974ecef5a19ea19cb7b13de0e40889b26e4b48b26af1331b3bef179f0b73ec56` |
| Unsigned Windows ZIP | `f176e3241418b6ba3b649145ff03104d7497c58fe915a001e282f54fb4fac546` |

Use `Get-FileHash -Algorithm SHA256 -LiteralPath '<downloaded file>'` on Windows and compare with the release checksum file. [Testing](TESTING.md) · [Status](STATUS.md).