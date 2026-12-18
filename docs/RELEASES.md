# Releases and installation

The newest candidate is [v15.5.0-preview.1](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v15.5.0-preview.1). It is a **prerelease**, with physical acceptance pending. [Older releases](RELEASE_HISTORY.md) are retained as archives.

## Android

Download `PACT-Android-15.5.0-preview.1.apk`. Its package ID is `io.github.suvrasandeep.pact`, versionCode 36, and it uses the established direct-install signing certificate. Install it **over** an existing signed PACT installation to preserve data. If Android reports a conflict, stop and report the exact error. Do not uninstall or clear app storage. A debug APK uses a different certificate and is not an update.

## Windows

Download `PACT-Windows-15.5.0-preview.1-unsigned.zip` and extract the entire archive into one folder. Run `pact.exe` with its DLLs and `data` folder alongside it. This ZIP is **unsigned**. Smart App Control or company policy may block it; there is no trusted installer yet. Do not change security settings solely for this preview.

## Browser

[Open PACT Web](https://pact-web-preview.suvra-stg.workers.dev) in a modern browser, then follow the QR/code flow in the phone app's Devices screen. Compare all 12 safety-code digits before approving. The Worker is deployed, but this exact phone/browser session and the access tiers have not passed physical acceptance. Use only fake data while testing.

## Verify the downloads

The release includes `SHA256SUMS.txt`. Expected SHA-256 values:

| Asset | SHA-256 |
| --- | --- |
| Android APK | `2dd0d48590d0d178081e034c1b6cbe92751e3bd4c33c4b9f311d7697e5030a9c` |
| Windows ZIP | `2c54f8e4b268fb64c0e3dbb629fa9f8a126c556b8a5ae48c4456ba1a76f5bcbe` |

On Windows, run `Get-FileHash -Algorithm SHA256 -LiteralPath '.\PACT-Android-15.5.0-preview.1.apk'` and compare the output. Public source tag and release assets represent the same v15.5 app/Web candidate. Android signing material is excluded from source. See [testing](TESTING.md) and [status](STATUS.md).
