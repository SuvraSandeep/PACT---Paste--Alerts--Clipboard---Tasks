# Testing and known limits

The v12 source passed private CI format, Flutter analysis/tests, Android debug build, Windows release build and technical MSIX packaging. Release CI checked the Android signing certificate; downloaded APK and ZIP SHA-256 matched published checksums. Public CI runs independent source checks.

## Device acceptance with fake data

1. Install the signed Android APK **over** the current signed PACT app. Verify old notes and folders remain. If package conflict appears, stop and preserve data.
2. Open a disposable `.txt`, edit its PACT copy and confirm the original is unchanged. Android Files open-with behavior varies by file manager.
3. Import a small JPEG, PNG or WebP. Check preview, search and repeat import. Confirm video is refused.
4. Pair matching builds on reachable Wi-Fi/hotspot, sync and verify, then confirm the item on the peer. Repeat opposite direction.
5. Interrupt Wi-Fi mid-transfer and retry. Failure must not say Verified and retry must not duplicate the photo.
6. Delete a photo, sync and confirm it disappears from the peer while only the deleting device gets a Bin copy. Restore and sync to confirm a new item appears.

Physical v12 results remain pending. Windows Smart App Control may block the unsigned ZIP; report that instead of disabling protection. Client-isolated networks and firewalls can prevent direct sync. Browser sync, video, photo backup and person photo sharing are outside v12.
