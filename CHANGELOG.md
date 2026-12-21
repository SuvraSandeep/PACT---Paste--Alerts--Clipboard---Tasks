# Changelog

## v16.6.0-preview.1 — 21 December 2026

Experimental Android, Windows, and PACT Web preview:

- **Note names & automatic titles:** Editable note name lives at the top of each note with unique automatic defaults from line 1 or date when left blank (including OCR captures and notes written from PACT Web).
- **App-matched PACT Web + clarity landing page:** Added the PACT favicon/branding, plain-English overview for first-time judges and users, direct v16.6 APK/Windows download links, full app-synced About interactive realm, app-style connected sidebar/cards/editor adapting to Read-only/Review & Save/Admin/Clipboard permissions, and clipboard-to-phone delivery receipts.
- **Verification:** Signed Android APK (`versionCode 45`, pinned cert), unsigned Windows ZIP (`--no-tree-shake-icons`), Flutter formatting/analysis, WSL tests (`168/169` + focused rerun), PACT Web (`28/28`), and `workerd` E2EE smoke passed. Physical device acceptance and Windows Store certification remain open.

## v16.4.0-preview.1 — 20 December 2026`n`nExperimental Android and Windows preview with an updated note editor, photo text recognition path and browser About/download experience. The Android APK is signed with the established direct-install key; Windows remains unsigned. Local Flutter formatting/analysis, Android and Windows builds, Web 22/22 and Worker bundling passed. Linux Flutter 163/164; Noise pairing and physical device acceptance remain open.`n`n
## v16.3.0-preview.1 — 20 December 2026`n`nExperimental public preview: photo organization, capture, enhancement, encrypted combined notes/photo backup and expanded About. The signed Android APK uses versionCode 42 and the existing PACT signing certificate; the Windows ZIP is unsigned. Local builds and Flutter analysis passed. Initial full Flutter suite: 152 passed, 6 failed. Physical acceptance and Store signing remain open.`n`n
## v16.0.1-preview.1 — 19 December 2026

Experimental prerelease with a signed Android APK, unsigned Windows ZIP and curated source. PACT now expands to **Personal Archive & Collaboration Tool**; historical repository names retain the earlier expansion.

- Folders, each folder's Topics and Spaces start collapsed; creating a folder or Topic opens the relevant group.
- Added Android camera capture and one-page document scanning with an editable on-device Latin OCR draft. Users choose whether to save the photo, text, both or neither.
- Fixed release-only ML Kit R8 missing optional-script warnings and an Android Gradle plug-in 9.3.1 lint crash by upgrading to 9.3.2. The patch version and versionCode 39 follow the build-fix convention.
- Local signed Android and unsigned Windows builds passed; GitHub asset hashes match. Public PR #5 final CI passed Android, Windows/MSIX and Web jobs after an earlier Maven HTTP 429 download failure. Private hosted CI did not receive a runner. Physical camera, update and sync acceptance remain pending; the Store-identity MSIX is not Store-certified or signed.

See [release status](docs/STATUS.md) and [testing](docs/TESTING.md).

## v15.6.0-preview.1 — 19 December 2026

Public experimental prerelease with a signed Android APK, unsigned Windows ZIP and curated source.

- Moved own-device pairing to the top of Devices and started nearby search from **Find my device**. Pairing still requires the short code and two-sided 12-digit safety confirmation; full-link and manual-address fallbacks remain.
- Added a skippable first-run tour and Help after Settings, with section guides and replayable lessons.
- Public PR CI passed Android, Windows and Web jobs. Local Flutter analysis, focused UI tests, signed Android build and Windows release build passed. The local full Ubuntu suite had intermittent loopback sync failures that passed on focused rerun; physical update, pairing and Help acceptance remain pending.

See [release status](docs/STATUS.md) and [testing](docs/TESTING.md).

## v15.5.0-preview.1 — 19 December 2026

Public experimental prerelease with signed Android APK, unsigned Windows ZIP and matching curated source.

- Added a separate To-Do section with line completion and an explicit note-name field currently labelled “Topic (Note name).”
- Added the Photos filter over photo-bearing notes. It currently shows note cards as well as standalone photos; a photos-only view remains to be built.
- Includes the v15.4 source paths for note photo attachments, opt-in clipboard sharing, NDEF smart tags and PACT Web access modes/refresh/review.
- The PACT Web Worker is deployed. Phone/browser physical pairing and permission-tier acceptance are pending.
- Local Flutter analysis, 117 Flutter tests, 15 Web tests and development-PC Windows launch passed. Android in-place update, two-device sync and protected-PC launch have not been accepted for this version.

See [release status](docs/STATUS.md) and [testing](docs/TESTING.md).

## v12.0.0-preview.1 — 5 December 2026

- Added editable `.txt` copies, photo import/preview/search and explicit owned-device Wi-Fi photo transfer.
- Tasks and 30-day Bin copies stayed device-local. Physical v12 acceptance remained pending.

Earlier public previews are retained as [legacy archives](docs/RELEASE_HISTORY.md). They are not validated update paths.
