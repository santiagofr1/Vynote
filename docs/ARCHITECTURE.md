# Architecture

How Vynote is put together, and the layer rules that keep it that way. For the sync protocol in detail see
[SYNC.md](SYNC.md).

## 1. Overview

Vynote is a Flutter app (Android, Linux, Windows) written in Dart, plus two Rust crates called through FFI:

- `native/vynote_native`: Argon2id, XChaCha20-Poly1305 (end-to-end encryption) and PNG encoding.
- `native/vynote_spell`: a Hunspell-compatible spellchecker.

Both are compiled by `hook/build.dart` (Dart native-assets hook, `native_toolchain_rust`) and bound from
`lib/sync/native_crypto_ffi.dart` and `lib/features/editor/spell/native_spell_ffi.dart`.

There is no state-management framework. State lives in `StatefulWidget`s and `ChangeNotifier` / `ValueNotifier`s, and
the UI listens with `ListenableBuilder`. Dependencies are passed by constructor. The one `InheritedWidget` is
`HandwritingScope`, which exposes the handwriting recognizer (Android only) to the whole app.

## 2. Layers

Imports only go down this diagram (a layer may always import itself):

```
                 main
                  |
                 app
                  |
              features
                  |
               shared
                  |
                l10n
                  |
         +--------+--------+
         |                 |
        io               sync
         |                 |
   +-----+-----+           |
   |           |           |
rendering   platform       |
   |           |           |
   +-----+-----+-----------+
         |
        data
         |
        core        flavor (leaf, used by anyone above)
```

Rules (source layer, what it may import besides itself):

| Layer       | May import                                                                                   |
|-------------|----------------------------------------------------------------------------------------------|
| `core`      | nothing else                                                                                 |
| `data`      | core                                                                                         |
| `platform`  | core, flavor                                                                                 |
| `rendering` | core                                                                                         |
| `io`        | core, data, rendering, platform, flavor                                                      |
| `sync`      | core, data, flavor                                                                           |
| `l10n`      | core, data, io, platform, sync                                                               |
| `shared`    | core, data, rendering, io, platform, sync, l10n, third_party, flavor                         |
| `features`  | core, data, rendering, io, platform, sync, l10n, shared, third_party, flavor (and other features: a screen may open another) |
| `app`       | everything except main                                                                       |
| `main`      | app, platform, core, flavor                                                                  |
| `flavor`    | nothing                                                                                      |

What lives where:

- `core`: the domain (`core/domain`: notebooks, sheets, strokes, text, items, mind maps, tools, geometry), the theme, `Log`.
  Pure Dart where possible, no I/O.
- `data`: `Storage` (files on disk), the `.sheet` binary codec, sync merge and path helpers.
- `io`: file formats and conversions: PDF/PNG export, folder import/export, media import, templates, thumbnails.
- `platform`: things that talk to the OS: handwriting recognition, clipboard, desktop window, link opening, voice
  recorder, updates.
- `rendering`: drawing without UI state: stroke painter, paper, mind-map painter, PDF pages, `SheetImageCache`.
- `sync`: Google Drive sync: controller, engine, remote stores, encryption, background task.
- `l10n`: translations (`.arb` files) and the generated `L` class.
- `shared`: widgets and dialogs used by several features.
- `features`: the screens: `editor`, `notebook`, `library`, `settings`, `export`.
- `app`: the app widget and the wiring (sync setup, flows that span features).
- `third_party`: vendored code (Hunspell bindings), not checked.
- `flavor.dart`: build-flavor flags (for example the F-Droid variant).

`tool/check_layers.sh` enforces these rules. It runs in `tool/test_pc.sh` and in CI (`.github/workflows/checks.yml`).
If a rule has to change, change it in both places: the table above and the script.

## 3. Domain model

All in `lib/core/domain/`, no Flutter.

- `Notebook`: metadata (title, sections, and the ordered list of `SheetMeta`: background, paper, size, spacing,
  bookmark, headings). It is what `notebook.json` stores. A `NotesIndex` lists the notebooks (`index.json`).
- `NotebookDoc`: the open notebook as one continuous strip of sheets. Strokes, text blocks and items live in global
  coordinates of the strip (sheet `k` starts at `k * kSheetStep`), so the editor, selection and undo behave as with one
  long page. Each element belongs to the sheet that holds its top edge (`sheetOfY`).
  - Lazy loading: all `SheetMeta` are always there, but elements exist only for the loaded sheets.
  - Dirty sheets: adding, replacing or removing elements marks the affected sheets; in-place edits call
    `markDirtyElement`. Saving writes only dirty sheets.
- `Stroke` / `StrokeMesh`: a stroke is points (x, y, pressure) plus paint params; the mesh is the triangulated shape
  that gets drawn.
- `TextBlock` / `RichBody`: text boxes with paragraphs, runs and styles.
- `Item`: images, notes, audio and other placed elements. All three (`Stroke`, `TextBlock`, `Item`) share one draw
  order through `Layered`.
- `MindMap`: nodes and edges of a mind-map item.
- `ToolState`: the selected tool, colors, pen presets and sizes.

Ports (`core/domain/ports.dart`): `MediaFiles` (where media files are), `PrefsSink` (save preferences), `SheetStore`
(media plus lazy load/unload of sheets) and `NotebookStore` (open, save, settle, read texts). `Storage` implements
them. Screens and the editor receive the small interface they need, so they do not depend on the whole `Storage` and
tests can pass a fake.

## 4. Storage

`Storage` (`lib/data/storage.dart` and the `storage/` parts) keeps everything in plain files:

```
<dir>/index.json                              notebooks (without their sheets)
<dir>/prefs.json                              chosen tools and preferences
<dir>/notebooks/<id>/notebook.json            order and data of the sheets
<dir>/notebooks/<id>/sheets/<sheet>.sheet     content of each sheet (binary)
<dir>/media/                                  images and audio (shared)
```

The `.sheet` format (`lib/data/sheet_codec.dart`, pure Dart so it can run in an isolate): `"ONS"` + version byte +
zlib of a body. The body is a length-prefixed JSON (texts, items, stroke attributes without points) followed by all
stroke points. Points are stored per stroke as x[], y[], pressure[]: x and y as integers in tenths of a unit, delta of
delta, zigzag varint; pressure as one byte. Encoding and decoding run in isolates.

Saves are incremental: only sheets marked dirty are written (plus `notebook.json` / `index.json` when their content
changed). After a write, `Storage.onSaved` tells the sync controller.

Golden rule of lazy loading: an unloaded sheet is never written (its file on disk is the truth), and a sheet is only
released from memory if what is in memory equals what is on disk (same content fingerprint).

## 5. Sync

Four pieces, each with one job:

- `SyncController` decides when: on app start and foreground, shortly after a save (debounce, with a max wait), by
  polling while in the foreground (faster while a notebook is open), on closing a notebook and on "Sync now". Never two
  passes at once; failures back off. It never throws to the UI: errors go to its state.
- `SyncEngine` decides what: one pass between `Storage` and a `RemoteStore`. For each file it compares the local hash,
  the remote hash and the base (the hash of the last version both sides agreed on, in `sync_state.json`). One side
  changed: copy it. Both changed: for a sheet, the local one stays and the remote one is added as a new sheet
  "(conflict)" right after it; `notebook.json` and `index.json` are merged (`data/sync_merge.dart`). Order: media,
  sheets, `notebook.json`, `index.json`, deletions last, so an interrupted pass never leaves a reference to something
  missing. It knows nothing about Google.
- `RemoteStore` is the remote interface (list, delta since a token, read, write, delete). `DriveRemoteStore` implements
  it on the Google Drive API. `EncryptedRemoteStore` is a decorator: it encrypts on upload, decrypts on download, and
  keeps a cache of encrypted hash to plaintext hash so the engine can keep comparing plaintext hashes.
- Encryption (`e2e_crypto.dart`): key from the passphrase with Argon2id (64 MiB, 3 passes, 1 lane) and a random salt
  stored in `crypto.json` (not secret); each file with XChaCha20-Poly1305, random 24-byte nonce, format `ONCR` +
  version + nonce + ciphertext + 16-byte tag, with version and path as associated data so a file cannot be moved to
  another path.

`SyncLock` is a `sync.lock` file in the data folder (PID, owner, time) so the foreground pass and the background pass
never run together. The background pass is a WorkManager task (`background_sync.dart`, Android) in another isolate.

Live apply: a notebook open in the editor is not skipped. The engine receives a `LiveNotebook` (implemented by the
notebook screen, see `features/notebook/live_apply.dart`) and applies cloud changes to memory and disk only when it is
safe (the sheet is not dirty, selected or being edited, and the disk file is still what the engine saw). Otherwise the
change waits and is applied when the notebook is closed or on "Refresh".

## 6. Editor

- `PageEditorState` (`features/editor/page_editor/page_editor.dart`) is big, so it is split into `part` files by topic
  (`pen_input`, `finger_gestures`, `selection_actions`, `text_editing`, `sheet_loading`, `sheet_view`, ...).
- `EditorViewport` is a standalone class that only computes: scrolls, scale, viewer size, which sheets and columns are
  visible. Caches, listeners and rebuilds stay in the state.
- `SheetLoader` is a standalone class for lazy loading: it asks the `SheetStore` for the sheets in the built range plus a
  margin, and a while after scrolling stops it releases the far ones (except those that cannot be released). The
  release margin is larger than the load margin so a sheet is not loaded and released in a loop. It knows nothing about
  widgets.
- `History` (`features/editor/tools/history.dart`): undo is a list of command objects (`EditAction`, sheet operations).
  An action does not hold document objects: it stores copies in the local coordinates of their sheet (sheet id plus
  position inside it) and resolves them against the document when applied. Moving, deleting or restoring sheets
  therefore cannot leave anything displaced.
- `SheetImageCache` (`rendering/sheet_image_cache.dart`): Impeller has no picture cache, so a batch of ink that does
  not change is rasterized to images, in horizontal strips (about 8000 points each, 4 to 32 strips per sheet) generated
  one at a time so no frame pays for a whole sheet. While scrolling, the cached image is drawn instead of the vectors.
  Visible sheets go first, then the ones ahead in the scroll direction; it never runs while the pen is busy.

## 7. The path of a stroke

1. `pen_input.dart` collects pointer events into a `Stroke` while the pen is down (drawn live by the live layer).
2. On pen up, `_commitStroke` smooths it, gives it the top `z` and puts it in `doc.strokes`, which marks the sheets it
   touches as dirty.
3. `_pushUndo` records an `EditAction` in `History` and `_changed()` tells the notebook screen.
4. The notebook screen starts a short timer (600 ms) and then calls `Storage.saveNotebook(doc)`.
5. `Storage` encodes only the dirty sheets (`.sheet`, in an isolate), writes them and calls `onSaved`.
6. `SyncController.notifySaved` waits for the debounce, then `SyncEngine` uploads the changed files through
   `EncryptedRemoteStore` (if enabled) and `DriveRemoteStore`.

The way back: the controller polls Drive changes; the engine downloads what changed, decrypts it and writes it to disk.
If the notebook is open, it goes through `LiveNotebook` into the open `NotebookDoc` when safe (the screen shows the new
content; the loader and the image cache drop the old sheet), and the library re-reads the index.

## 8. Logging rule

Use `Log` (`lib/core/log.dart`) for what is not normal but does not take anything down: an error that is swallowed so the
app can continue. A file that does not exist is normal and is not logged. A file that exists but cannot be read, is broken
(invalid JSON or binary), or could not be written, renamed or deleted is logged with `Log.w`, even if the app recovers by
itself: that is what is needed to understand a "I lost something" report.

## 9. Where to add things

- A domain rule (geometry, text, notebook behavior): `core/domain`, with a unit test. No Flutter imports.
- A file format or conversion: `io` (or the binary sheet format in `data`).
- Something that talks to the operating system: `platform`.
- A new screen or a feature-only widget: `features/<x>`.
- A widget or dialog used by several screens: `shared`.
- Drawing code that does not hold UI state: `rendering`.
- A new remote or sync behavior: `sync`, behind `RemoteStore`; the engine must stay unaware of the provider.
- A new text for the UI: `lib/l10n/app_es.arb` (the template) and the other `.arb` files, then `flutter gen-l10n`.
