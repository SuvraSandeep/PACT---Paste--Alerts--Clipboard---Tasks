# PACT v16.6.0 experimental preview

PACT — Personal Archive & Collaboration Tool — is available for Android and Windows as an experimental preview alongside the updated PACT Web companion workspace. This release includes a signed Android APK, an unsigned Windows portable ZIP, and a SHA-256 checksum file.

## What to download

- **Android:** `PACT-Android-v16.6.0-preview.1-signed.apk`, package `io.github.suvrasandeep.pact`, `versionName 16.6.0`, `versionCode 45`. Install over the previous signed PACT app without uninstalling or clearing data. Signing certificate SHA-256: `f6bea1d0fd0a62d94e378329b2afffc78233150f676f1e8c91719c71f428b998`.
- **Windows:** `PACT-Windows-v16.6.0-preview.1-unsigned.zip`. Extract every file before opening `pact.exe`. The archive is unsigned; Windows Smart App Control / Application Control or company policy may block it until Store certification completes. Do not weaken Windows security solely for testing.
- Verify downloads against `SHA256SUMS.txt` before installing:
  - `PACT-Android-v16.6.0-preview.1-signed.apk`: `90827321a99fbd94aba7c20555fbeaf9810413fd4601c99d81377de1eaf9f87f` (`110,495,283` bytes)
  - `PACT-Windows-v16.6.0-preview.1-unsigned.zip`: `a2ab84b36529cbbd4abf3f6d97f616203b084bcc7d4aefad20161495045a340e` (`16,761,016` bytes)

## Verification and open checks

- **Flutter & Dart:** `dart format --output=none --set-exit-if-changed lib test` and `flutter analyze --no-pub` passed cleanly with zero issues. In Ubuntu 24.04 WSL, `flutter test --no-pub -j 1` passed 168/169 tests; `test/phone_to_phone_sync_test.dart` hit the known WSL transient Noise/Yamux timing failure in the full run and passed on its focused rerun. On Windows, native `sqlite3.dll` FFI tests remain blocked by local Application Control policy (`error code 4551`).
- **Builds:** Signed Android APK compiled and verified in Ubuntu 24.04 WSL (`apksigner` + `aapt`). Windows Release `pact.exe` (`71,680` bytes) compiled cleanly via Visual Studio Build Tools (`--no-tree-shake-icons` to bypass the local Application Control block on `font-subset.exe`), while launching unsigned `pact.exe` locally on the protected laptop was blocked by Application Control.
- **PACT Web:** `node --test *.test.mjs cloudflare/*.test.mjs` passed `28/28`, `wrangler deploy --dry-run` bundled cleanly, and `npm run smoke:worker` passed against local `workerd`. The landing page explains PACT clearly for judges and first-time visitors and links directly to `/download/android` and `/download/windows` (`v16.6.0-preview.1`).
- **Open acceptance gates:** Physical Android in-place update (`versionCode 45`), physical camera/OCR, physical PACT Web admin/review/clipboard receipt (`TC-112`..`TC-115`), two-device Wi-Fi sync, and Windows launch on an unmanaged / Store-signed PC remain pending owner verification.
