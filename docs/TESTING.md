# Testing and known limits

The v15.6 candidate passed all three public PR CI jobs: Android analysis/full tests/debug build, Windows build and Web tests/Worker checks. It also passed local Flutter analysis, 23 focused UI tests and signed Android/Windows release builds. In one 122-case local Ubuntu full run, two existing loopback sync cases failed intermittently; the affected files passed 9/9 on focused rerun. Local network reliability remains an open observation. The live Cloudflare Worker was unchanged from v15.5 and previously passed HTTPS reachability checks. Private hosted Actions were blocked before runner allocation by the account's compute allowance; that is not a compilation result.

Physical v15.6 acceptance is **not recorded**. Use fake notes, disposable photos and an ordinary NDEF test tag. Record device/OS, version, Pass/Fail/Not run and the exact error.

1. Install the signed APK **over** PACT. Check existing saved notes and photos remain. Stop on an update conflict; do not uninstall.
2. Create a note, change its name and folder, reopen it and export a `.txt` copy. Create a separate To-Do list, mark one line done and reopen it.
3. Import a disposable photo and attach one to a note. Inspect Photos and report if text-bearing note cards appear. Lock a folder with a photo and confirm private content is excluded.
4. On one device choose **Show code on this device**. On the other choose **Find my device**; search should start automatically. Select its name, enter the six-character short code, compare all 12 safety digits on both screens and confirm on both. Sync a fake note and photo in both directions, then compare inventories. Retry after a network interruption; report duplicates or false “verified” states. If search fails, try the full pairing link or manual address under Connection help. Do not approve a mismatched safety code.
5. On the first launch, skip the tour and restart the app: it should stay dismissed. From Help after Settings, replay the whole tour and open a section guide. Use contextual Help from Notes, Photos, Tasks and Devices; the matching section should appear. Confirm the tour remains readable on a narrow phone and Windows.
6. Open [PACT Web](https://pact-web-preview.suvra-stg.workers.dev), pair with a fresh code, and compare all safety-code digits. Test View Only, refresh, one approved and one rejected Review & Save edit, disconnect and reconnect. Test other modes only with disposable content.
7. If available, try an ordinary NDEF tag. Never scan a payment card. Confirm clipboard sharing is off until enabled.
8. Extract the full Windows ZIP and launch `pact.exe` on the intended PC. Record any policy block without weakening protection.

Known limits: local sync needs reachable Wi-Fi and both apps open; browser access needs internet; the Windows ZIP is unsigned; Bin recovery copies are local and expire after 30 days; user-facing Folder + Title and photos-only screens are not yet implemented. No guaranteed background sync or reminder delivery is claimed.
