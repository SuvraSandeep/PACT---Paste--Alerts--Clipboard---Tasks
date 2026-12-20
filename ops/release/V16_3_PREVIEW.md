# PACT v16.3.0 experimental preview

PACT means **Personal Archive & Collaboration Tool**. Version `16.3.0+42` adds the owner's photo organization, capture, enhancement, backup, and About changes. The Android package is `io.github.suvrasandeep.pact` and uses the established direct-install certificate (SHA-256 `f6bea1d0fd0a62d94e378329b2afffc78233150f676f1e8c91719c71f428b998`). Install the signed APK over an existing signed PACT release without uninstalling or clearing data. If Android reports a package conflict, stop and report it.

The Windows ZIP includes the full Flutter runtime and `pact.exe`. Extract all files before opening. **It is unsigned.** Windows Smart App Control or company policy may block it; this preview is not a trusted Windows installer. A Store-certified MSIX is still pending. A batch file or local self-signature cannot make this EXE trusted.

## Local verification

- Windows release EXE and Android release APK compiled from the v16.3 app tree.
- Flutter analysis passed with no issues.
- First Linux Flutter test run: 152 passed, 6 failed. After test corrections, the second full run had 154 passes and 4 failures: the About widget flow and narrow layout, folder navigation expectation, missing-photo fallback expectation, and a phone-to-phone Noise negotiation timeout. The photo sync test passed on the second run while the phone-to-phone network test timed out, so local network testing remains inconclusive. Public CI passed Windows packaging and all 15 Web tests; its Android job failed 3 Flutter tests. Private CI was denied runners before steps. **The pipeline is not green.**
- Android APK versionCode `42`, versionName `16.3.0`, package ID and protected signing certificate were verified locally. Release asset SHA-256 values are in `SHA256SUMS.txt`.

## Owner acceptance still needed

1. Install the APK **over** the existing app; confirm saved notes and photos remain.
2. Take a fake photo, scan its text, enhance it and check its folder and unique title.
3. Pair two devices on reachable Wi-Fi, sync a fake note and photo, and confirm matching content.
4. On an unrestricted Windows PC, extract the entire ZIP and open `pact.exe`; report any policy block or runtime error. Do not change Windows security settings just for this preview.

Do not place real passwords, card details, or private documents in a competition demo.
