# Current release status

**Updated 20 December 2026.** [PACT v16.4.0-preview.1](https://github.com/SuvraSandeep/PACT-Personal-Archive-Collaboration-Tool/releases/tag/v16.4.0-preview.1) is an **experimental preview**. Older previews are retained in the [release history](RELEASE_HISTORY.md).

| Area | Verified | Still open |
| --- | --- | --- |
| Android | Release APK compiled; package `io.github.suvrasandeep.pact`, versionName `16.4.0`, versionCode `43` and established signing certificate checked | In-place update with saved data retained; physical camera/OCR and photo recovery |
| Windows | Release EXE compiled locally | ZIP is unsigned; Store certification and protected-PC installation pending |
| App tests | Formatting and analysis passed; Linux suite 163/164 | Noise loopback pairing test failed again on focused rerun; two-device physical sync not accepted |
| Browser | Web tests 22/22 and Worker dry-run bundle passed | Live deployment of v16.4 Web changes and physical pairing/access/reconnect tests |

Use disposable notes and photos while testing. Do not uninstall PACT or clear its data to bypass an update conflict, and do not weaken Windows security settings for the unsigned ZIP. [Install](RELEASES.md) · [Roadmap](ROADMAP.md) · [Testing](TESTING.md).