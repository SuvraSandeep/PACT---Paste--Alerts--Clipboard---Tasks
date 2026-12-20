# Android camera and Windows Store signing — v16 candidate

**CHG-0118 correction (19 December 2026):** The v16.0.1 Android release contains the capture service, but its Camera action was rendered only in the standalone Notes layout. The production `PactShell` supplies an `InboxWorkspaceController`, making that layout unreachable. Candidate `16.2.0+41` moves **Scan document**, **Take photo**, and **Open files** into the shell-managed Notes/Photos view. The scan action launches the scanner directly; the photo action launches the ordinary camera directly. All 15 widget tests and Flutter analysis pass. WSL built the original-key signed APK; `apksigner` confirms the pinned certificate and `aapt` confirms package/versionCode `41`. APK SHA-256 is `6f35063f5c6af7d94d0d1381fe9979cfac032ee0edc4ba3c02a46e337dcf5537`. Physical scan/OCR and in-place update checks remain pending. Do not claim the v16.0.1 release has an accessible capture button.

**Release update:** Private [v16.2.0-preview.1](https://github.com/SuvraSandeep/PACT-private/releases/tag/v16.2.0-preview.1) contains that APK from main commit `bc63d343`; GitHub's asset digest matches the local hash. The v16.2 Windows EXE and Store-identity MSIX also compiled. The MSIX manifest identity/publisher match Partner Center, version `16.2.0.0`, SHA-256 `efe58c1d97ccce38853b7f2f05a80acf44a8eb1c3f1fc96f8ec6269dc3eb1d36`. Both EXE and MSIX remain `NotSigned`, and no v16.2 Windows asset was released. Local self-signing is not a Smart App Control fix; Microsoft requires a trusted-provider certificate for direct EXE trust. The free Store route signs the MSIX only after certification.

**Status (19 December 2026):** The `16.0.1+39` signed Android release APK, Windows release EXE and Store-identity MSIX built locally. The Android package/certificate/version match the update path; exact checksums and results are in [the QA log](../qa/CHANGE_TEST_LOG.md). The `16.0.1.0` MSIX SHA-256 is `2f5c7b9d8efef2799cefe8aa46d7c4d2fc7b1f5a3e21e8118c9f4b53589980d7`. No physical Android capture/OCR or Microsoft Store installation result is recorded. The Windows executable and MSIX are **unsigned**.

## User journey

1. Open Notes or Photos on Android and tap **Camera**.
2. Choose **Take photo** for an ordinary camera image. The photo is saved as soon as the camera returns it. (CHG-0119: the earlier **Scan a document** option and its Google Play services scanner were removed because it failed on the owner's device.) Open the photo and use **Scan for text** to read its words with on-device Latin OCR; check and edit the text, then **Save as note** or **Copy**. **Enhance** improves contrast and sharpness and keeps the original in the Recycle Bin for 30 days.
3. Review the captured image. PACT runs on-device Latin text recognition. Recognized lines are grouped into blocks with blank lines between blocks. This is an editable draft, not a guarantee that columns or paragraphs are perfect.
4. Choose **Save photo**, **Save photo and text**, **Save text only**, or **Discard**. The image and text are separate items. No item is saved before this choice. The current folder/topic is used; a locked folder must be unlocked first.
5. Use the existing owned-device **Sync** action to transfer saved public notes/photos over reachable Wi-Fi. The local Bin and locked folders keep their existing exclusion rules.

Windows has **Open files** for photo import. The ML Kit camera/scanner/OCR plug-ins are Android only; the Windows camera button is not shown. Camera capture does not make a photo “ultra HD” beyond the camera sensor. **Clean scan** means document crop and filters.

## Implementation and privacy

- `DocumentCaptureService` wraps `image_picker` for camera capture and `google_mlkit_text_recognition` for Latin OCR. The ordinary camera relies on the platform camera app, so PACT requests no camera permission of its own. Enhance uses the pure-Dart `image` package (`photo_enhancer.dart`).
- The app requests one JPEG page from the scanner. Its existing `LocalItemRepository.importPhoto` validates image formats and the 25 MB limit and deduplicates photo content. `createTextInFolder` validates note length and folder/topic existence. Photos and text follow the existing storage/sync model after saving.
- OCR is performed on the device. Review the extracted text before saving, especially numbers, credentials, multi-column pages, and non-Latin scripts. This preview only enables the bundled Latin recognizer. Do not use camera/OCR to store real secrets until the applicable Vault path is built and accepted.
- `image_picker`, the recognition plug-in and `image` are platform dependencies. See [ADR-018](ADR-018-android-document-capture.md) for alternatives and limitations.

## Edge cases and acceptance

| Case | Current behavior | Acceptance check / remaining work |
| --- | --- | --- |
| Camera canceled | Returns to Notes; nothing saved | Android physical test |
| OCR finds no text or fails | Photo remains available for review/save; text actions are hidden | Android physical test, with poor lighting and blank page |
| Scanner unavailable or first-use model download fails | Error says capture did not finish and offers ordinary photo/Open files fallback | Test on a device with and without Play services if available |
| User discards | No repository write occurs | Android physical test |
| Photo save succeeds but text save fails | Error states photo was saved, preventing a false “nothing saved” message | Inject a text write failure in a future widget/repository test |
| Oversized or unsupported camera output | Repository rejects it; no new item is saved | Physical large image test; improve error specificity if observed |
| Camera process killed by OS | Camera app may return lost data on next launch; recovery is not yet implemented | Add `image_picker.retrieveLostData()` recovery before release acceptance |
| Paragraphs/columns/languages | Blank line between OCR blocks; Latin script only; user can edit | Physical multi-paragraph, two-column, and non-Latin samples; never promise exact layout |
| Locked folder | Capture action requests unlock before proceeding | Physical Android locked-folder test |
| Sync or duplicate | Existing import deduplicates exact image content; sync is manual and existing network limits apply | Two-device fake photo and extracted note comparison |

## Windows signing gate

**19 December 2026 update (CHG-0117):** The app now shows “Personal Archive & Collaboration Tool” under its About mark and in the Settings About entry. The stale v15.5/v10 About labels were removed. Version `16.1.0+40` compiled locally as a Windows release EXE and Store-identity MSIX `16.1.0.0`. Flutter analysis and focused About widget tests passed. The MSIX is 17,880,732 bytes, SHA-256 `a918407cf3ceb6ffdb3798d1ae9d5782b2e9df50f0bb30e3c698910f0802dc35`, and has identity `SuvraSandeepDwibedy.PACTPersonalArchiveCollaborati`. `Get-AuthenticodeSignature` says `NotSigned` for both the MSIX and EXE. It is a private local candidate, not a released or protected-PC-tested build. The old v16.0.1 public and private ZIPs remain unsigned.

**What fixes the Windows block:** Complete the PACT product's first Partner Center submission (pricing/availability is saved as free/public audience/direct link only; properties, age rating, current-version screenshots and logo, privacy/support URLs, and package upload remain), submit it for certification, then install the **Store-signed MSIX** on the protected laptop. Microsoft signs MSIX during Store submission; the raw `pact.exe` inside a GitHub ZIP does not inherit that signature. If GitHub-hosted EXE distribution is required, separately acquire trusted code signing for the executable and test Smart App Control on a target PC. Do not disable Smart App Control as a release workaround. [Microsoft's Store submission requirements](https://learn.microsoft.com/en-us/windows/apps/publish/publish-your-app/create-app-submission?pivots=store-installer-msix) and [MSIX signing guide](https://learn.microsoft.com/en-us/windows/msix/package/sign-msix-package-guide) support this path.

The selected product name **PACT — Personal Archive & Collaboration Tool** is reserved as a draft MSIX/PWA app in Partner Center. Store ID: `9P04F24PK68N`; [Store product link](https://apps.microsoft.com/detail/9P04F24PK68N) (the listing is not published yet). The short name **PACT** was unavailable. Product Identity showed `Package/Identity/Name` = `SuvraSandeepDwibedy.PACTPersonalArchiveCollaborati`, `Package/Identity/Publisher` = `CN=DE02DEE3-4EB5-43C2-A250-B9F5E4C27A90`, and PublisherDisplayName = `Suvra Sandeep Dwibedy`. These exact values are in the private `app/pubspec.yaml` candidate.

Partner Center submission 1 is open as a draft. As checked on 19 December 2026, **Pricing and availability** and **Properties** are Complete. Properties declares Productivity, personal-information use, and a draft privacy-policy text; unsupported default declarations for OneDrive backup, alternate-drive installation, and screen recording were cleared. **Age ratings, Packages, and Store listings** are Not started; the certification button is disabled. No package has been uploaded or certified. The privacy text needs owner review before submission.

The age-rating page opens an IARC questionnaire and states that Partner Center will share the publisher display name and email with IARC. It was inspected but left unanswered; accurate answers and the owner's review of that disclosure are required before completion.

The current `pact.exe` and GitHub ZIP are unsigned. Store certification can sign a matching **MSIX**, not retroactively sign those files. To finish:

1. Build and inspect a Store-intended MSIX from the exact reviewed source. The patch release uses package version `16.0.1.0`; match its icons, registered identity, app name, and supported Windows architecture. Do not upload a placeholder-identity package.
2. Complete Store listing, policy declarations, screenshots, privacy/support links, pricing, audience and direct-link visibility for the user's accountless-tester goal. User review is the final gate before submission. Microsoft certification and signing, then protected-PC installation/launch, are still required.
3. Record Store package link, certificate/signer verification, signed-out tester installation result, and Smart App Control behavior in QA. A Store-signed MSIX does not make the raw GitHub EXE signed.

The Store name reservation expires if the app is not submitted within Partner Center's stated three-month window. The curated v16.0.1 experimental public source and release are now published; its Windows ZIP remains unsigned. A subsequent About-screen naming change is private source only until a new build and release are verified.
