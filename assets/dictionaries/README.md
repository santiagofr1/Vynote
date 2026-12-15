# Spell-check dictionaries

Hunspell dictionaries used by the spell checker on every platform.
They come from <https://github.com/LibreOffice/dictionaries> (folders `es/`, `en/` and `pt_BR/`):

| File | Language | License |
| --- | --- | --- |
| `es_AR.aff`, `es_AR.dic` | Spanish (Argentina) | GPL 3+ / LGPL 3+ / MPL 1.1+ (see `LICENSE-es_AR.md`) |
| `en_US.aff`, `en_US.dic` | English (US) | see `LICENSE-en_US.txt` |
| `pt_BR.aff`, `pt_BR.dic` | Portuguese (Brazil) | LGPL 3 / MPL (see `LICENSE-pt_BR.txt`) |

They ship as Flutter assets (`pubspec.yaml`) on Linux, Windows and Android. The engine that reads them is the Rust
crate `native/vynote_spell` (spellbook); on Android the system spell checker is the fallback, and the pure Dart Hunspell
in `lib/third_party/hunspell` (MIT, see the LICENSE in that folder) is the fallback where the native library is missing.
