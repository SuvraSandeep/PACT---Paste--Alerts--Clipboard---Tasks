# Public release status

**Updated:** 19 December 2026

[v15.5.0-preview.1](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v15.5.0-preview.1) is the newest public **experimental prerelease** with matching Android, Windows and Web source. The [v12 release](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v12.0.0-preview.1) remains an earlier archived candidate, not the latest version.

## Verified

- The v15.5 Android release APK has package `io.github.suvrasandeep.pact`, version `15.5.0+36`, and the established signing certificate. The Windows ZIP is unsigned. Both private release assets were SHA-256 verified before public publication.
- Local Flutter analysis passed, 117 sequential Flutter tests passed, 15 Web tests passed, and the Windows executable launched on the development PC. These are build and local smoke results.
- The Worker at [PACT Web](https://pact-web-preview.suvra-stg.workers.dev) is deployed and served the tested HTML, JavaScript, Android association file and health endpoint. Deployment does not prove phone/browser pairing.

## Still to verify on physical devices

- Android update over the existing app with saved data retained; notes, photos and To-Do behavior.
- Android/Windows or phone-to-phone sync and inventory verification on actual devices.
- Browser pairing, View Only, Review & Save one change at a time, Admin, clipboard access, refresh, reconnect and disconnect/revoke.
- NFC with an ordinary NDEF test tag, photo attachments and private-folder exclusion.
- Windows launch on a protected tester PC. Smart App Control or company policy may block the unsigned ZIP.

## Known design gaps

The note editor still calls its title a “Topic” and navigates Folder → Topic, despite the requested Folder + Title model. The Photos section currently shows photo-bearing note cards and standalone photos, despite the requested photos-only section. These are open UI issues, not completed features.

Use fake data. Do not uninstall Android PACT or clear its data to bypass an update conflict. Do not weaken Windows device protection to open the ZIP. [Testing card](TESTING.md) · [installation guide](RELEASES.md).
