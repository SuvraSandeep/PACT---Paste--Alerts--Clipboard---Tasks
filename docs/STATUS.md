# Current release status

**Updated 20 December 2026.** The latest [public v16.3.0-preview.1](https://github.com/SuvraSandeep/PACT---Paste--Alerts--Clipboard---Tasks/releases/tag/v16.3.0-preview.1) is an **experimental preview**. This page is the evidence check for the [roadmap](ROADMAP.md); older releases are in the [release history](RELEASE_HISTORY.md).

| Area | Verified so far | Still open |
| --- | --- | --- |
| Android package | Local release APK compiled; package `io.github.suvrasandeep.pact`, versionName `16.3.0`, versionCode `42`, and the established direct-install signing certificate were checked | Install over the owner's existing app with notes/photos retained; physical camera and text-recognition test |
| Windows package | Local release EXE and public CI Windows preview/MSIX packaging passed | ZIP is unsigned; Smart App Control or company policy may block it. Store certification and protected-PC install are pending |
| App tests | Flutter analysis passed. Second local full suite passed 154/158 | About, folder navigation, missing-photo display and phone-to-phone Noise negotiation failures need investigation. Public Android CI failed 3 Flutter tests |
| PACT Web | Public CI Web checks passed; the preview Worker is deployed | Physical phone/browser pairing, access scope, reconnect and revoke acceptance |
| Device sync | Code and test coverage exist for paired local transfer | Repeatable Android↔Windows and phone↔phone physical verification, interrupted transfer and network-change recovery |

The owner reported **“Text detection is unavailable”** on Android. PACT currently hides the underlying OCR exception, so the cause has not been confirmed. A blank-page/no-text result has a different message. The saved photo is retained. This is a known diagnostic and acceptance gap.

Use disposable notes and photos for testing. Do not uninstall PACT or clear its data to bypass an Android update conflict. Do not change Windows security settings merely to open this unsigned preview. [Install and test](RELEASES.md) · [Detailed test guidance](TESTING.md) · [Roadmap](ROADMAP.md).