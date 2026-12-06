# F-Droid build

What is in this folder:

- `io.github.santiagofr1.vynote.yml`: draft of the F-Droid metadata (build recipe) for `fdroiddata`.
- `handwriting_mlkit.dart`: stub that replaces `lib/editor/handwriting_mlkit.dart` in the F-Droid variant (no ML Kit,
  so no handwriting recognition: titles are typed with the keyboard).

The variant is produced by `tool/fdroid_prepare.sh`, which removes ML Kit from `pubspec.yaml`, copies the stub, sets
`kFdroid = true` (no self-updater) and drops the `REQUEST_INSTALL_PACKAGES` permission. It edits tracked files, so run
it only on a clean copy.

## Try it by hand

```sh
git worktree add /tmp/vynote-fdroid HEAD && cd /tmp/vynote-fdroid
tool/fdroid_prepare.sh && flutter pub get && VYNOTE_UNSIGNED=1 flutter build apk --release --dart-define-from-file=google_oauth.json
unzip -o -q build/app/outputs/flutter-apk/app-release.apk 'classes*.dex' -d dex
grep -a -c -l 'Lcom/google/mlkit/\|Lcom/google/android/gms/' dex/*.dex   # must find nothing
```

The APK is unsigned on purpose (`VYNOTE_UNSIGNED=1`): F-Droid signs it with its own key.

`google_oauth.json` (committed) holds the ID and secret of the Google OAuth client of type "Desktop app". Google does
not treat the secret of an installed app as confidential (anyone can pull it out of the APK), and the browser flow uses
PKCE, so it is safe to publish. F-Droid builds from source without CI secrets, so it needs this file for Drive sync.

## Submit to F-Droid

1. Fork https://gitlab.com/fdroid/fdroiddata.
2. Copy `io.github.santiagofr1.vynote.yml` to `metadata/` in the fork (update `versionName`, `versionCode` and `commit`
   to the latest `vX.Y.Z` tag).
3. If you have `fdroidserver`: `fdroid lint io.github.santiagofr1.vynote` and
   `fdroid build -v -l io.github.santiagofr1.vynote`.
4. Open a merge request using the "App inclusion" template.

Each release tag carries a commit that sets `version: X.Y.Z+CODE` in `pubspec.yaml`, which is where F-Droid reads the
version from.

Note: F-Droid signs with its own key, so the APK from GitHub and the one from F-Droid cannot update each other; to
switch between them you have to uninstall first (the notebooks are lost unless exported or synced).
