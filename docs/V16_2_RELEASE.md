# PACT v16.2.0 preview 1 — Android document capture

**Experimental preview. Physical-device acceptance is pending.**

The previous Android release contained the document capture code, but its Camera control was hidden in the actual app layout. This preview places **Scan document**, **Take photo**, and **Open files** at the top of Notes and Photos.

Scan document opens the Android document scanner for page detection, crop, and readability cleanup. PACT then offers an editable Latin OCR draft. You choose to save the photo, the text, both, or neither. OCR can misread numbers, columns, and paragraphs; review it before saving. The scanner may need Google Play services and a first-use component download. Take photo and Open files remain fallbacks.

## Android installation and test

Download `PACT-Android-v16.2.0-preview.1-signed.apk` and install it **over** the existing signed PACT app. Do not uninstall or clear app data if installation fails. Package `io.github.suvrasandeep.pact`, versionCode `41`, and the original direct-install certificate were verified. SHA-256: `6f35063f5c6af7d94d0d1381fe9979cfac032ee0edc4ba3c02a46e337dcf5537`.

Check that your saved notes remain. In Notes and Photos, find the three new actions. Scan a fake one-page paper; edit the detected text, save photo and text, then confirm both items appear. Try cancel/discard and confirm no item is saved. Report phone model, Android version, app version, and exact failure text if something goes wrong.

## Verification and limits

The production-shell widget regression passed with all 15 widget tests; Flutter analysis and the locally signed release APK build passed. The uploaded private asset digest matched the local APK. Hosted private CI failed before runners were assigned and ran zero steps. Physical camera/OCR, update/data retention, and two-device sync acceptance remain unverified.

No Windows binary is attached to this preview. The current Windows EXE and Store-identity MSIX compile but are unsigned. A locally self-signed EXE will not make protected PCs trust it. The free trusted distribution route is Microsoft Store certification of the MSIX; that submission is still pending. The older [v16.0.1 ZIP](https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/releases/tag/v16.0.1-preview.1) remains available as an explicitly unsigned experimental build.
