# Current release status

**Updated 21 December 2026.** [PACT v16.6.0-preview.1](https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/releases/tag/v16.6.0-preview.1) is an **experimental preview**. Older previews are retained in the [release history](RELEASE_HISTORY.md).

| Area | Verified | Still open |
| --- | --- | --- |
| Android | Release APK compiled; package `io.github.suvrasandeep.pact`, versionName `16.6.0`, versionCode `45` and established signing certificate `f6bea1d0...b998` verified | In-place update with saved data retained; physical camera/OCR and photo recovery |
| Windows | Release `pact.exe` and portable ZIP compiled locally (`--no-tree-shake-icons`) | ZIP is unsigned; local launch blocked by Application Control; Store certification and protected-PC installation pending |
| App tests | Formatting and analysis passed; Linux suite `168/169` + focused Noise pairing rerun pass | Transient Noise loopback timing failure in full Linux suite; two-device physical sync not accepted |
| Browser | Web tests `28/28`, Worker dry-run bundle, and local `workerd` E2EE smoke passed | Physical pairing/access/reconnect/clipboard-receipt tests (`TC-114` / `TC-115`) |

Use disposable notes and photos while testing. Do not uninstall PACT or clear its data to bypass an update conflict, and do not weaken Windows security settings for the unsigned ZIP. [Install](RELEASES.md) · [Roadmap](ROADMAP.md) · [Testing](TESTING.md).
