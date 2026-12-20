# ADR-018: Android document capture with reviewed OCR

**Date:** 19 December 2026
**Status:** Candidate implementation; physical acceptance pending
**Change:** CHG-0115

## Decision

Offer a camera action on Android Notes/Photos. Use the platform camera through [`image_picker`](https://pub.dev/packages/image_picker), and Google's Play-services-backed [ML Kit document scanner](https://developers.google.com/ml-kit/vision/doc-scanner/android) for detected document edges, crop, rotation, and filters. Use [ML Kit text recognition](https://developers.google.com/ml-kit/vision/text-recognition/v2/android) to suggest an editable Latin text draft. The user chooses what to save. No automatic note or photo write occurs after capture alone.

Keep Windows file import as the fallback. Do not claim that scan filters increase actual image resolution, guarantee OCR fidelity, or support all scripts. The first Android release uses a one-page JPEG scan to fit the existing 25 MB photo storage and owned-device sync path. Recycle Bin and private-folder rules remain unchanged.

## Alternatives considered

- **Custom Flutter camera and document detection:** More control and less reliance on Play services, but substantial camera lifecycle, edge-detection, crop, perspective, filter, and device QA work. Deferred until the packaged scanner proves insufficient.
- **Upload images to a cloud OCR API:** Requires infrastructure, sensitive-content transfer, cost, and a changed privacy contract. Rejected for local-first capture.
- **Plain camera only:** Smaller dependency surface but does not meet the user's document readability request. Retained as the fallback route.

## Consequences and gates

- Scanner availability depends on Google Play services and first-use model delivery; it remains a beta API. An unavailable scan must leave existing user data untouched and offer the ordinary camera/Open files route.
- OCR paragraphs are approximated by recognized text blocks and require user review. Latin only is bundled in this candidate. Numbers, tables, columns, handwriting, and non-Latin documents need physical testing before any quality claim.
- The scanner and recognition Flutter plug-ins are MIT licensed; image_picker is maintained by the Flutter team. This decision adds Android native dependencies and requires Android debug/release compilation on the same version used for distribution.
- Release acceptance requires physical camera cancel, scan, OCR edit, save/discard, locked folder, oversized image, lost camera activity recovery, and two-device sync tests. A debug APK compilation is necessary but not sufficient.

## Update (CHG-0119, 20 December 2026)

The Play-services document scanner (google_mlkit_document_scanner) is no longer used. The owner saw the scan action fail on every attempt, and the generic error text hid the cause, so the crop-and-cleanup step was dropped rather than guessed at. Android now offers **Take photo** through image_picker. **Scan for text** runs on-device Latin OCR (google_mlkit_text_recognition) from an opened photo, shows an editable result, and saves nothing until the person chooses **Save as note** or **Copy**. **Enhance** is pure Dart (image package): rotate by camera orientation, stretch levels (1% clipped), gentle brightness correction, light sharpen. The enhanced file is saved as a new photo that keeps the original's folder, name and topic. The original goes to this device's Recycle Bin for 30 days, so the content-addressed photo ID and sync checks stay valid. Trade-off: no automatic page-edge detection or perspective crop.

Second pass: Rotate and Crop use the same image package and the same replace-and-undo path as Enhance. etrieveLostData() is called once at start-up on Android and a recovered picture is saved to Inbox. Text found by Scan for text can be kept with the photo (photos.ocr_text, never synced) so search finds it.

## Update (CHG-0126, 20 December 2026)

The owner's signed v16.3 APK showed "Text detection is unavailable" for every photo (CHG-0123). The project uses Android Gradle Plugin 9.3.2. AGP 9 turned on R8 strict full mode for keep rules, so `-keep class X` no longer keeps constructors. ML Kit and Firebase components create their registrars by reflection, so R8 removed the constructors they need and the recognizer could not start in release builds. Debug builds and `flutter test` do not run R8, which is why automated checks never saw it. This is the most likely cause; it is confirmed by a published AGP 9 + ML Kit report, not yet by a logcat from the owner's phone.

Fix: `app/android/app/proguard-rules.pro` now keeps `ComponentRegistrar` constructors, `com.google.mlkit.**`, `com.google.firebase.components.**` and the plugin classes, and `app/android/gradle.properties` sets `android.r8.strictFullModeForKeepRules=false` so other libraries' older consumer rules keep their earlier meaning. In Dart, `DocumentCaptureService.readText` now passes ML Kit an upright JPEG copy (camera rotation applied, longest side at most 2560 px) in the temporary folder instead of the stored `.image` file, retries with Latin when another script fails, awaits recognizer close, and throws `TextScanException` with the platform error code (never photo text or paths). The photo viewer shows a cause-specific message.

Alternatives considered: only adding keep rules (kept, but other plugins could hit the same R8 change); only the gradle flag (kept as a safety net, but explicit rules document the dependency); switching to Play-services unbundled models (adds a download step and a new failure mode). Acceptance still needs a signed release APK on a physical phone.
