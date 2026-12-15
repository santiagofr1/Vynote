# Spell-check dictionaries

Hunspell dictionaries used by the desktop (Linux and Windows) spell checker.
They come from <https://github.com/LibreOffice/dictionaries> (folders `es/`, `en/` and `pt_BR/`):

| File | Language | License |
| --- | --- | --- |
| `es_AR.aff`, `es_AR.dic` | Spanish (Argentina) | GPL 3+ / LGPL 3+ / MPL 1.1+ (see `LICENSE-es_AR.md`) |
| `en_US.aff`, `en_US.dic` | English (US) | see `LICENSE-en_US.txt` |
| `pt_BR.aff`, `pt_BR.dic` | Portuguese (Brazil) | LGPL 3 / MPL (see `LICENSE-pt_BR.txt`) |

They are installed only in the desktop packages (`data/dictionaries/` next to the executable);
the Android app uses the system spell checker and does not ship them.

The engine that reads them is a pure Dart Hunspell implementation vendored in
`lib/third_party/hunspell` (MIT, see the LICENSE in that folder).
