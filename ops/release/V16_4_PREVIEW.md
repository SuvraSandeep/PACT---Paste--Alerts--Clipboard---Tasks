# PACT v16.4.0 experimental preview

PACT — Personal Archive & Collaboration Tool — is available for Android and Windows as an experimental preview. This release has a signed Android APK, an unsigned Windows ZIP, and a checksum file.

## What to download

- **Android:** `PACT-Android-v16.4.0-preview.1-signed.apk`, package `io.github.suvrasandeep.pact`, versionCode `43`. Install it over the previous signed PACT app. Do not uninstall or clear data if installation fails.
- **Windows:** `PACT-Windows-v16.4.0-preview.1-unsigned.zip`. Extract every file before opening `pact.exe`. This ZIP is unsigned; Windows Smart App Control or company policy may block it. Store certification is still pending.
- Compare each download with `SHA256SUMS.txt` before installing.

## Verification and open checks

Flutter formatting and analysis passed. The Windows release EXE compiled locally. The PACT Web suite passed 22/22 tests. The Linux Flutter suite passed 163 tests and failed one loopback Noise pairing test; its focused rerun failed again. Physical Android update, OCR, photo recovery, device sync and protected Windows installation still need owner testing. This release is experimental; do not use real credentials or irreplaceable data for testing.

The PACT Web download buttons and QR codes lead to the corresponding release assets. The website's About dialog explains the app and browser connection flow. The browser service uses an internet relay; local device sync uses reachable Wi-Fi or a hotspot.
