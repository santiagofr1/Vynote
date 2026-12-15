# How to Contribute to Vynote

Thanks for pitching in! Every contribution counts: code, issues, ideas, documentation, tests on other tablets or translations.

## Getting Started

```sh
git clone https://github.com/<your-username>/Vynote   # your fork
cd Vynote
flutter pub get            # installs dependencies
flutter run                # runs the app on a connected tablet or emulator
flutter test               # pure-logic tests, on the PC
```

You need Flutter on the *stable* channel. To build for the tablet you also need the Android SDK and JDK 21
(with `JAVA_HOME` pointing to it).

## Branches

- **`main`**: what gets published. Every push builds and makes a release (APK, `.deb` and `.exe`), so it only receives
  merges from `dev`.
- **`dev`**: features already tested on the tablet. When a few of them are ready together, `dev` is merged into `main`.
- **Working branches** (`feat/…`, `fix/…`): branch off `dev` and merge back into `dev`. **PRs target `dev`**, not
  `main`. Once merged, they get deleted.

## Before Sending a PR

- `flutter analyze` with no new warnings. If your change adds a warning, fix it before asking for review.
- `flutter test` has to be green.
- **Don't run `dart format`.** The repo is written at about 120 columns and doesn't use a formatter: running it reformats
  whole files and dirties the diff. Keep the style of the code around yours.
- One PR per topic. If it's a big change (a new feature, or something that touches a lot of the architecture), it's
  best to open an issue first to talk it through.
- If you touch the UI or the pen, test on a real tablet and say so in the PR. The PR template has a checklist for that.

## Tablet Tests

```sh
tool/run_tests.sh             # integration suite on the tablet connected via adb
BACKUP=1 tool/run_tests.sh    # same, but also downloads a copy of your real notebooks
```

`tool/run_tests.sh` installs a separate app, **"Vynote Test"** (`io.github.santiagofr1.vynote.test`), with its own data.
It never touches the real app or your notebooks: at the end, it checks that the real app and its files are still the same.

`INTEGRACION=1 tool/test_pc.sh` (on top of the usual unit tests) runs the full integration suite (`app_test.dart` and
`layout_sizes_test.dart`) in the Linux app, simulating the tablet screen; whatever needs the real pen, ML Kit or the
background sync still needs a device. The app runs on a virtual display (Xvfb) so no window pops up; use `VER=1` to see it.

Without a tablet you can also use an Android emulator that mimics it (1200 x 2000 at 240 dpi, landscape, 110 % font
size): `tool/emulador.sh` creates and boots it headless (it needs KVM), then `DEV=emulator-5554 tool/run_tests.sh` runs the
full suite on it, and `tool/emulador.sh parar` shuts it down.

Rule for new features: **every new feature adds a case to the matching file in `integration_test/cases/` (registered from `integration_test/app_test.dart`, the single entry point).** If needed, also add a
pure-logic test in `test/`.

## Google Drive Sync

To try the sync with Google Drive, build with the project's Google client:
`flutter run --dart-define-from-file=assets/config/google_oauth.json`. Without it the app works the same, except that
**Connect with Google** warns that it needs to be configured. The sync tests (`test/sync/`) use an in-memory fake
remote and don't need anything from Google.

## Performance

If your change could affect speed or memory (drawing, loading, saving, scrolling), measure it:

- `tool/perf.sh`: measures notebooks of 50, 100, 200 and 400 pages on the tablet (takes about 15–25 minutes).
  `SIZES=100,200 tool/perf.sh` runs only those sizes.

Paste the numbers from before and after into the PR.

## Where Everything Lives

```
lib/core/        domain (pure Dart: notebooks, sheets, strokes, text, tools), theme, log
lib/data/        Storage (files on disk), the .sheet binary codec, sync merge
lib/io/          file formats and conversions: PDF/PNG export, import, templates, thumbnails
lib/platform/    things that talk to the OS: handwriting, clipboard, window, links, recorder, updates
lib/rendering/   stroke drawing (meshes), paper, PDF pages, the ink image cache
lib/sync/        Google Drive sync: controller, engine, remote stores, encryption, background task
lib/l10n/        translations (.arb files) and the generated `L` class
lib/shared/      widgets and dialogs used by several features
lib/features/    screens: editor, notebook, library, settings, export
lib/app/         the app widget and the wiring between features
lib/third_party/ vendored code
native/          Rust crates (vynote_native: crypto and PNG; vynote_spell: spellchecker)
```

The layer rules and the architecture are in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md); `tool/check_layers.sh` enforces them.
If a piece of logic can go in `lib/core/domain/` without depending on Flutter, put it there and cover it with tests.

## Translations

The app is translated with Flutter's `gen-l10n`: Spanish (`app_es.arb`, the base), English (`app_en.arb`) and Brazilian
Portuguese (`app_pt.arb`). A key missing from a language falls back to Spanish. To add or change a text, edit the
`.arb` files and run `flutter gen-l10n`; the generated code lives in `lib/l10n/` and is committed. Names of languages
are always written in their own language and are not translated. The tests run in Spanish.

## Style

- Comments are written in **Spanish**. Interface texts are never written in the code: they go in `lib/l10n/app_es.arb`
  (the template, with a `@key` description for each one) and are read with `context.l10n.key`.
- Follow the rules in `analysis_options.yaml`.
- Small, focused changes: one PR, one topic.

## Reporting a Bug

Use the [bug report template](https://github.com/santiagofr1/Vynote/issues/new/choose). Include:

- **Tablet model** (for example, Galaxy Tab S6 Lite SM-P620) and **pen** (S Pen, USI or other).
- **Android version**.
- **Vynote version**: the release tag (for example, `v1.0.42`) or the commit if you built it yourself.
- What you did, what you expected and what happened. If it crashed, tell us whether it happened when opening a notebook
  or while writing.

## License

By contributing, you agree that your contribution will be published under the project's
[GPL v3 or later](LICENSE) license.
