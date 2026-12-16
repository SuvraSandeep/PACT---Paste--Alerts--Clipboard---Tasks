# Releases and installation

[Public GitHub Releases](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases) contain Android APKs, Windows ZIPs, matching SHA-256 files and notes. A public tag identifies the corresponding clean source snapshot. Use [v12](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v12.0.0-preview.1) for current testing; the [23 older releases](RELEASE_HISTORY.md) are legacy archives, not verified update paths.

**16 December status:** The public v12 APK and Windows ZIP remain the matching pair in this repository. See [release status](STATUS.md) for the validation required before recommending a later public version.

## Android

Install the **signed** APK over an existing signed PACT app to keep data. Do not uninstall or clear app data if Android reports package conflict. CI debug APKs use different signing and cannot update a signed install.

## Windows

Extract the whole ZIP into one new folder. Keep `pact.exe`, DLLs and `data` together. The archive is unsigned; Smart App Control or company policy may block it. There is no trusted Windows installer yet. Do not disable protection solely for testing.

## Checksum

Compare each downloaded file with its `.sha256` asset. In PowerShell:

```powershell
Get-FileHash -Algorithm SHA256 -LiteralPath '.\PACT-Android-v12.0.0-preview.1-signed.apk'
```

See [device acceptance](TESTING.md).
