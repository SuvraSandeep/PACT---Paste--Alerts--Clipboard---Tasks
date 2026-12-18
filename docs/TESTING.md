# Testing and known limits

The v15.5 candidate passed local Flutter analysis, 117 sequential Flutter tests and 15 Web tests. Android and Windows release packages were built locally. The Windows executable launched on the development PC. The live Cloudflare Worker passed HTTPS reachability checks. Hosted Actions were blocked before runner allocation by the account's compute allowance; that is not a compilation result.

Physical v15.5 acceptance is **not recorded**. Use fake notes, disposable photos and an ordinary NDEF test tag. Record device/OS, version, Pass/Fail/Not run and the exact error.

1. Install the signed APK **over** PACT. Check existing saved notes and photos remain. Stop on an update conflict; do not uninstall.
2. Create a note, change its name and folder, reopen it and export a `.txt` copy. Create a separate To-Do list, mark one line done and reopen it.
3. Import a disposable photo and attach one to a note. Inspect Photos and report if text-bearing note cards appear. Lock a folder with a photo and confirm private content is excluded.
4. Pair two supported devices on reachable Wi-Fi, compare their code, sync a fake note and photo in both directions, then compare inventories. Retry after a deliberate network interruption; report duplicates or false “verified” states.
5. Open [PACT Web](https://pact-web-preview.suvra-stg.workers.dev), pair with a fresh code, and compare all safety-code digits. Test View Only, refresh, one approved and one rejected Review & Save edit, disconnect and reconnect. Test other modes only with disposable content.
6. If available, try an ordinary NDEF tag. Never scan a payment card. Confirm clipboard sharing is off until enabled.
7. Extract the full Windows ZIP and launch `pact.exe` on the intended PC. Record any policy block without weakening protection.

Known limits: local sync needs reachable Wi-Fi and both apps open; browser access needs internet; the Windows ZIP is unsigned; Bin recovery copies are local and expire after 30 days; user-facing Folder + Title and photos-only screens are not yet implemented. No guaranteed background sync or reminder delivery is claimed.
