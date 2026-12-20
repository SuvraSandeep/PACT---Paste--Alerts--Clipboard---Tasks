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
