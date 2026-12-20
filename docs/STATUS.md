# Public release status

**Updated:** 20 December 2026

v16.2.0-preview.1 is the current **experimental Android and Windows prerelease**. It fixes the missing Android camera actions in the production app shell. The [v16.2 release](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v16.2.0-preview.1) contains a signed Android APK and an **unsigned** Windows x64 ZIP; both are listed in `SHA256SUMS.txt`. The ZIP may be blocked on protected PCs. Web code is unchanged.

## Verified

- The v16.2 Android release APK has package `io.github.suvrasandeep.pact`, version `16.2.0+41`, and the established signing certificate. The shell-layout widget suite passed 15/15, Flutter analysis passed, and the original-key signed release build passed. Its public GitHub digest matches local SHA-256 `6f35063f5c6af7d94d0d1381fe9979cfac032ee0edc4ba3c02a46e337dcf5537`. The v16.2 Windows x64 release ZIP contains the EXE, runtime DLLs and Flutter assets; its public GitHub digest matches local SHA-256 `1354a9bb1ae66ff9d1fd1048835aada58ff0504d280ff3cfc3f9bd0eacaf73e2`. The EXE is `NotSigned`; Windows launch on a protected PC is not verified. The Store-identity MSIX is validated in a Microsoft Store draft, but certification and trusted installation remain pending.
- The previous v16.0.1 source had capture code but hid the button in the real shell. v16.2 places **Scan document**, **Take photo**, and **Open files** at the top of Android Notes/Photos. This is verified by the shell widget test, not yet by a physical camera test.
- The v16.0.1 Android release APK has package `io.github.suvrasandeep.pact`, version `16.0.1+39`, and the established signing certificate. The Windows ZIP is unsigned. Both private release assets and the checksum file were SHA-256 verified before public publication.
- Local signed Android and Windows release builds passed. Flutter analysis passed. The same Dart UI code passed 26 focused tests before Gradle-only release fixes; a local focused rerun stalled after 11 passes and was interrupted. Public PR #5 final CI run `50515358286` passed all three jobs: Flutter formatting, analysis, full tests, Android debug build, Windows/MSIX packaging and Web checks. Its first run `50489174026` had failed only at Android dependency download because Maven Central returned HTTP 429; that failure is retained as history. Private hosted Actions failed before runner allocation (zero steps). Two older network integration cases were intermittent in the prior full Ubuntu run; local network reliability remains open.
- The Worker at [PACT Web](https://pact-web-preview.suvra-stg.workers.dev) is deployed and served the tested HTML, JavaScript, Android association file and health endpoint. Deployment does not prove phone/browser pairing.

## Still to verify on physical devices

- Android update over the existing app with saved data retained; notes, photos, To-Do, collapsed Folders/Topics/Spaces and the camera/document/OCR flow.
- Android/Windows or phone-to-phone sync and inventory verification on actual devices.
- Nearby search, short-code entry, safety-code confirmation, skippable first-run tour and contextual Help on Android and Windows.
- Browser pairing, View Only, Review & Save one change at a time, Admin, clipboard access, refresh, reconnect and disconnect/revoke.
- NFC with an ordinary NDEF test tag, photo attachments and private-folder exclusion.
- Windows launch on a protected tester PC. Smart App Control or company policy may block the unsigned ZIP. The Partner Center product has a validated MSIX draft, but that package has not been Store-certified or signed.

## Known design gaps

The note editor still calls its title a “Topic” and navigates Folder → Topic, despite the requested Folder + Title model. The Photos section currently shows photo-bearing note cards and standalone photos, despite the requested photos-only section. Device pairing QR camera capture is not implemented; the new camera button captures notes/photos, not device pairing. Document scanning needs suitable Google Play services and may download components on first use; OCR is Latin only and its paragraph grouping is an editable approximation. Camera process-death recovery is not implemented. These are open limits, not completed acceptance.

Use fake data. Do not uninstall Android PACT or clear its data to bypass an update conflict. Do not weaken Windows device protection to open the ZIP. [Testing card](TESTING.md) · [installation guide](RELEASES.md).
