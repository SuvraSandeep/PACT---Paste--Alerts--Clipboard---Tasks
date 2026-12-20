# PACT v16.2.0 preview 1 — Android capture and Windows preview

**Experimental preview. Physical-device acceptance is pending.**

The previous Android release contained the document capture code, but its Camera control was hidden in the actual app layout. This preview places **Scan document**, **Take photo**, and **Open files** at the top of Notes and Photos.

Scan document opens the Android document scanner for page detection, crop, and readability cleanup. PACT then offers an editable Latin OCR draft. You choose to save the photo, the text, both, or neither. OCR can misread numbers, columns, and paragraphs; review it before saving. The scanner may need Google Play services and a first-use component download. Take photo and Open files remain fallbacks.

## Android installation and test

Download `PACT-Android-v16.2.0-preview.1-signed.apk` and install it **over** the existing signed PACT app. Do not uninstall or clear app data if installation fails. Package `io.github.suvrasandeep.pact`, versionCode `41`, and the original direct-install certificate were verified. SHA-256: `6f35063f5c6af7d94d0d1381fe9979cfac032ee0edc4ba3c02a46e337dcf5537`.

Check that your saved notes remain. In Notes and Photos, find the three new actions. Scan a fake one-page paper; edit the detected text, save photo and text, then confirm both items appear. Try cancel/discard and confirm no item is saved. Report phone model, Android version, app version, and exact failure text if something goes wrong.

## Verification and limits

The production-shell widget regression passed with all 15 widget tests; Flutter analysis and the locally signed release APK build passed. The uploaded private asset digest matched the local APK. Hosted private CI failed before runners were assigned and ran zero steps. Physical camera/OCR, update/data retention, and two-device sync acceptance remain unverified.

## Windows x64 preview

Download `PACT-Windows-v16.2.0-preview.1-unsigned.zip`, extract the entire ZIP, and run `pact.exe` with the DLLs and `data/` beside it. This is a portable **unsigned** preview, not a trusted installer. Smart App Control or company policy may block it; do not weaken device security to run it. The ZIP contains the EXE and Flutter runtime assets; SHA-256: `1354a9bb1ae66ff9d1fd1048835aada58ff0504d280ff3cfc3f9bd0eacaf73e2`. A Store-identity MSIX is validated in a Microsoft Store draft but has not been certified or signed. Store certification signs the MSIX, not the raw GitHub EXE. Protected-PC Windows launch has not been verified. Android-only camera scanning and OCR are unavailable on Windows.
