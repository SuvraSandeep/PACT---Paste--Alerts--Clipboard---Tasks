# Public release status

**Updated:** 19 December 2026

[v15.6.0-preview.1](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v15.6.0-preview.1) is the newest public **experimental prerelease** with matching Android and Windows source. Web code is unchanged from v15.5. The [v12 release](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v12.0.0-preview.1) remains an earlier archived candidate.

## Verified

- The v15.6 Android release APK has package `io.github.suvrasandeep.pact`, version `15.6.0+37`, and the established signing certificate. The Windows ZIP is unsigned. Both private release assets were SHA-256 verified before public publication.
- Public PR CI passed its Android analysis/test/debug-build, Windows build and Web jobs. Local Flutter analysis and 23 focused UI tests passed. The signed Android and Windows release builds passed. Two network integration cases failed intermittently in the 122-case local Ubuntu full run and passed together on focused rerun; local network reliability remains open despite the hosted pass.
- The Worker at [PACT Web](https://pact-web-preview.suvra-stg.workers.dev) is deployed and served the tested HTML, JavaScript, Android association file and health endpoint. Deployment does not prove phone/browser pairing.

## Still to verify on physical devices

- Android update over the existing app with saved data retained; notes, photos and To-Do behavior.
- Android/Windows or phone-to-phone sync and inventory verification on actual devices.
- Nearby search, short-code entry, safety-code confirmation, skippable first-run tour and contextual Help on Android and Windows.
- Browser pairing, View Only, Review & Save one change at a time, Admin, clipboard access, refresh, reconnect and disconnect/revoke.
- NFC with an ordinary NDEF test tag, photo attachments and private-folder exclusion.
- Windows launch on a protected tester PC. Smart App Control or company policy may block the unsigned ZIP.

## Known design gaps

The note editor still calls its title a “Topic” and navigates Folder → Topic, despite the requested Folder + Title model. The Photos section currently shows photo-bearing note cards and standalone photos, despite the requested photos-only section. Device pairing QR camera capture is not implemented; nearby search, full-link paste and manual address are available. These are open UI issues, not completed features.

Use fake data. Do not uninstall Android PACT or clear its data to bypass an update conflict. Do not weaken Windows device protection to open the ZIP. [Testing card](TESTING.md) · [installation guide](RELEASES.md).
