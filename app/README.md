# PACT app

This Flutter package contains the Android and Windows v16.2.0 source. It includes local notes, folders and Topics, To-Do, photos, Android document scan/camera actions with editable Latin OCR, device pairing/sync, the first-run tour and contextual Help, plus experimental Vault, clipboard, NFC and PACT Web integration. Settings → About expands PACT as **Personal Archive & Collaboration Tool**.

The v16.2 signed Android release built locally with package `io.github.suvrasandeep.pact`, versionCode `41`, and the same direct-install certificate as the previous release. The 15-case widget suite and Flutter analysis passed. Private PR checks failed before runner allocation, with zero source steps. A v16.2 Windows EXE and Store-identity MSIX also built locally, but neither is signed; no v16.2 Windows asset is offered here. Physical camera/OCR and Android in-place update acceptance are pending. Do not use real credentials in the preview.

See the [repository README](../README.md) for installation, the [release status](../docs/STATUS.md) for verification limits and the [test guide](../docs/TESTING.md) for device checks. Flutter 3.50.0 and Java 17 were used for the release build.
