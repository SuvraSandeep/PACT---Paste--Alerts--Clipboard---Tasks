# PACT v16.0.1 preview 1

**PACT — Personal Archive & Collaboration Tool** is a local-first Android and Windows app. This is an **experimental prerelease** for testing with fake notes and disposable photos. Physical camera/OCR, update and sync acceptance is still pending.

## New in this preview

- Folders, their Topics and Spaces start collapsed. Creating a folder or Topic opens the relevant group.
- Android Notes and Photos now have **Camera**. Take an ordinary photo or scan one document page for cropping and cleanup. Review an editable Latin-script text draft, then save the photo, text, both or neither.
- The Windows MSIX build uses the reserved Store identity. It has **not** been certified or signed by Microsoft.

## Install

- **Android:** Download `PACT-Android-v16.0.1-preview.1-signed.apk`. It has package `io.github.suvrasandeep.pact`, versionCode `39`, and the original direct-install signing certificate. Install it over the current signed PACT app; **do not uninstall or clear data**. If Android reports a package conflict, stop and report it.
- **Windows:** Download and fully extract `PACT-Windows-v16.0.1-preview.1-unsigned.zip`; keep `pact.exe`, its DLLs and `data` together. This ZIP is **unsigned** and may be blocked by Smart App Control or company policy. Do not weaken protection to run it. The Store-signed installer is pending.
- Compare downloads with `SHA256SUMS.txt`. APK SHA-256: `cf60f337f8d5ec43d15e04bf7a20364cfb92db160e01960b7b8f73528607ac49`. ZIP SHA-256: `e086410ce9315fdcab4997364406c48dc27e20f3a2de20e06b24558bb5e602a9`.

## What to test and report

1. Android update over the previous signed app: confirm saved items remain.
2. Folders, Topics and Spaces start closed; creating a folder/Topic opens it.
3. On Android, try Take photo, Scan document, edit the recognized text, each save choice, cancel, and a poor-light or blank page. Report exact error messages and phone/Android version.
4. Pair with another device on reachable Wi-Fi or a hotspot, compare the full safety code, sync a fake note and photo, and verify both inventories.

## Known limits and evidence

The signed Android release, Windows release package, package/version/certificate and SHA-256 hashes were verified locally. Public PR #5 final CI run `50515358286` passed Flutter formatting, analysis, full tests, Android debug build, Windows/MSIX packaging and Web checks. The first run `50489174026` failed its Android dependency download on Maven Central HTTP 429; the final rerun passed. A local focused rerun was interrupted after 11 passes when WSL stopped responding; the same Dart UI code passed 26 focused tests before Gradle-only release changes. Hosted private Actions executed zero steps because no runner was assigned. Document scanning can require a first-use Google Play services download. OCR supports Latin script and its paragraph grouping is an editable approximation. Camera process-death recovery is not implemented. Photos still includes photo-bearing note cards, and the note-name field still says “Topic (Note name).” No physical test result is claimed.

See the [installation guide](https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/blob/v16.0.1-preview.1/docs/RELEASES.md), [status](https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/blob/v16.0.1-preview.1/docs/STATUS.md), and [test guide](https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/blob/v16.0.1-preview.1/docs/TESTING.md).
