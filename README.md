<p align="center"><img src="docs/img/icon.png" width="128" alt="Vynote"></p>

# Vynote

**A free handwritten notes app for Android tablets with a stylus, synced with your Linux or Windows PC.**

**Website: [santiagofr1.github.io/Vynote](https://santiagofr1.github.io/Vynote/)** · [Download](https://github.com/santiagofr1/Vynote/releases/latest)

[![Release](https://img.shields.io/github/v/release/santiagofr1/Vynote?color=brightgreen)](https://github.com/santiagofr1/Vynote/releases/latest)
[![Release workflow](https://github.com/santiagofr1/Vynote/actions/workflows/release.yml/badge.svg)](https://github.com/santiagofr1/Vynote/actions/workflows/release.yml)
[![Downloads](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2Fsantiagofr1%2FVynote%2Fstats%2Fdownloads.json&query=%24.total&label=downloads&color=blue)](https://github.com/santiagofr1/Vynote/releases)
[![License: GPL v3](https://img.shields.io/badge/license-GPLv3-blue.svg)](LICENSE)
[![PRs welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](CONTRIBUTING.md)
[![Platform: Android | Linux | Windows](https://img.shields.io/badge/platform-Android%20%7C%20Linux%20%7C%20Windows-3DDC84.svg)](https://github.com/santiagofr1/Vynote/releases/latest)
[![Made with Flutter](https://img.shields.io/badge/made%20with-Flutter-02569B.svg?logo=flutter&logoColor=white)](https://flutter.dev)

Vynote is a handwritten note-taking app for Android tablets: write with a stylus like the S Pen, annotate PDFs, and type
with the keyboard when you need it. It's free and open source, it works offline, and your notes stay yours: they live on
your device, with no accounts and no servers of ours. If you want, your own Google Drive keeps the tablet and your PC in
sync.

It's available in English, Spanish and Brazilian Portuguese.

Vynote is also listed in [Open Source Android Apps](https://github.com/pcqpcq/open-source-android-apps), in the
[Productivity category](https://github.com/pcqpcq/open-source-android-apps/blob/master/categories/productivity.md), and in
[Awesome Note-Taking](https://github.com/tehtbl/awesome-note-taking).

## What it solves

- **Your notes are on the tablet, but you study or work on the PC.** The same notebooks open in the Linux and Windows
  app, and they sync on their own through your own Google Drive.
- **You don't want to hand your notes to someone else's server.** There are no accounts or servers of ours: everything
  stays on your devices and in your Drive, and with end-to-end encryption not even Google can read it.
- **You can't find that topic in a 60-page notebook.** Mark your handwritten titles and the index numbers them and takes
  you straight to each one.
- **You have to study from a PDF or a worksheet.** Import it and write, highlight and answer right on top, on the
  tablet or on the PC.
- **Your sketches and diagrams come out messy.** Draw a shape, hold the pen still, and it turns into a neat line,
  circle, rectangle or polygon.
- **You need to move or back up a notebook.** Export it as PDF, PNG or a `.vynote` file and take it to another
  device.

## Features

### Handwriting with a stylus

- Ink that responds to pen pressure, with several pen tips, a highlighter and your own colors.
- Neat shapes: draw roughly, hold the pen still, and it snaps into a clean shape you can still resize.
- The pen button erases, so you never have to switch tools.
- Typed text with the usual formatting (headings, lists, bold, colors) next to your handwriting.
- Images, sticky notes and voice recordings on the page.

### Editing

- Select anything with a box or a tap, then move, resize, rotate, copy or reorder it.
- Every change can be undone, including adding, moving or deleting pages.

### Finding your notes

- An index built from your handwritten titles, numbered by level, that takes you to each one.
- A page panel with thumbnails to jump around, bookmark and reorder pages.
- Search across typed text, sticky notes and page titles.
- A library with nested folders, favorites and PIN-locked notebooks.

### Paper and templates

- Ruled, grid, dotted and plain backgrounds, plus templates (Cornell, to-do list, music staff, planners), all at real
  paper size, so they print to scale.
- Your own templates from any image, and a style per page or for the whole notebook.
- An infinite canvas when a page isn't enough.

### PDF annotation

- Import a PDF and write, highlight and answer right on top of it.
- Export notebooks as PDF or PNG, or as a `.vynote` file to back them up or move them; whole folders export and import
  as a `.zip`.

### Sync between tablet and PC

- Optional Google Drive sync between the tablet and the Linux and Windows apps, merged page by page
  ([how it works](docs/SYNC.md)).
- End-to-end encryption with a passphrase, so only your devices can read your notes.
- On the PC, a layout made for mouse and keyboard: menu bar, a ribbon with tabs, section tabs, an Index / Pages
  panel and a status bar; a library with a folder tree, a list with preview or covers; an eraser tool and real
  full screen (F11). Notebooks open ready to type, with zoom on Ctrl + mouse wheel and keyboard shortcuts
  (Ctrl+/ lists them).

### Reading and presenting

- Reading mode to go through your notes without touching anything by mistake, and full screen.
- A Material You look that follows your tablet's theme, and works on phones too.

## Screenshots

### Android

<table>
  <tr>
    <td align="center"><img src="docs/img/01_notebook.png" width="260" alt="A physics notebook with handwriting, a lens diagram, a highlighter and a sticky note"><br><sub><b>Notebook</b>: handwriting with pressure, keyboard text, highlighter and notes.</sub></td>
    <td align="center"><img src="docs/img/02_page_panel.png" width="260" alt="The page panel with thumbnails of each page in the notebook"><br><sub><b>Page panel</b>: thumbnails to jump to, move or mark each page.</sub></td>
    <td align="center"><img src="docs/img/03_library.png" width="260" alt="The library with folders and notebooks"><br><sub><b>Library</b>: folders, favorites and thumbnails of your notebooks.</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/img/04_index.png" width="260" alt="The Index panel with the notebook titles numbered by level"><br><sub><b>Index</b>: handwritten titles numbered by level, with the panel to jump to each one.</sub></td>
    <td align="center"><img src="docs/img/05_shapes.png" width="260" alt="Neat shapes drawn from strokes, with handles to stretch and rotate"><br><sub><b>Shapes and selection</b>: neat shapes made from your strokes, with handles to stretch and rotate.</sub></td>
    <td align="center"><img src="docs/img/06_pdf.png" width="260" alt="An imported PDF with highlighting and handwritten answers on top"><br><sub><b>Annotated PDF</b>: an imported PDF with highlighting and handwritten answers on top.</sub></td>
  </tr>
</table>

### Desktop (Linux and Windows)

<table>
  <tr>
    <td align="center"><img src="docs/img/08_pc_notebook.png" width="400" alt="The notebook on the PC with a menu bar, a ribbon with tabs, section tabs and the Index panel"><br><sub><b>Notebook on the PC</b>: menu bar, ribbon with tabs, section tabs and the Index / Pages panel.</sub></td>
    <td align="center"><img src="docs/img/09_pc_text.png" width="400" alt="Typing in a text block on the PC, with the text formatting in the ribbon"><br><sub><b>Typing</b>: bold, colors, sizes, styles, lists and alignment right in the ribbon.</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/img/10_pc_library.png" width="400" alt="The library on the PC as a list, with the folder tree on the left and a preview of the selected notebook on the right"><br><sub><b>Library</b>: folder tree, a list with pages and dates, and a preview of the selected notebook.</sub></td>
    <td align="center"><img src="docs/img/11_pc_library_covers.png" width="400" alt="The library on the PC showing notebook covers"><br><sub><b>Covers</b>: one click switches the library to notebook covers.</sub></td>
  </tr>
  <tr><td colspan="2" align="center"><img src="docs/img/07_sync.png" width="800" alt="The same notebook open on the tablet and in the Linux app, synced with Google Drive"><br><sub><b>Tablet and PC in sync</b>: the same notebook on the tablet and in the Linux app, with Google Drive.</sub></td></tr>
</table>

## Installation

### From the APK (easiest)

1. Download `Vynote-vX.Y.Z.apk` from the [latest release](https://github.com/santiagofr1/Vynote/releases/latest).
   If you'd rather not have any Google components, download `Vynote-vX.Y.Z-foss.apk` instead (see below).
2. Open it on your tablet. If Android asks, enable **Install unknown apps** for the browser
   or file manager you use.
3. Follow the installer's steps.

The app updates itself: when you open it, it looks for a new version on GitHub, shows you what's new, and asks whether
you want to install it. It never touches your notebooks.

### With Obtainium (updates handled for you)

[Obtainium](https://github.com/ImranR98/Obtainium) installs apps straight from their official releases and keeps them
up to date.

1. Install Obtainium on your tablet.
2. Tap this button on the tablet and confirm in Obtainium:

   <a href="https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/%7B%22id%22%3A%22io.github.santiagofr1.vynote%22%2C%22url%22%3A%22https%3A%2F%2Fgithub.com%2Fsantiagofr1%2FVynote%22%2C%22author%22%3A%22santiagofr1%22%2C%22name%22%3A%22Vynote%22%2C%22additionalSettings%22%3A%22%7B%5C%22apkFilterRegEx%5C%22%3A%20%5C%22%5EVynote-v%5B0-9.%5D%2B%5C%5C%5C%5C.apk%24%5C%22%7D%22%7D"><img src="docs/img/badge_obtainium.png" height="48" alt="Get it on Obtainium"></a>

That's all: Obtainium picks the right file and tells you when there's a new version. You don't need it if you're happy
with the app's own updates.

### Without Google components

The `-foss` APK leaves out every Google component. You lose turning handwriting into text and the built-in updater;
everything else works the same, including sync with your own Google Drive. To get it with Obtainium, use
[this link](https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/%7B%22id%22%3A%22io.github.santiagofr1.vynote%22%2C%22url%22%3A%22https%3A%2F%2Fgithub.com%2Fsantiagofr1%2FVynote%22%2C%22author%22%3A%22santiagofr1%22%2C%22name%22%3A%22Vynote%22%2C%22additionalSettings%22%3A%22%7B%5C%22apkFilterRegEx%5C%22%3A%20%5C%22-foss%5C%5C%5C%5C.apk%24%5C%22%7D%22%7D) instead.

Both versions use the same signature, so you can switch from one to the other without losing your notebooks.

> **F-Droid:** Vynote will be submitted to [F-Droid](https://f-droid.org) again in 2027. Until then, use the APK or
> Obtainium.

### On Linux (Debian/Ubuntu)

Using the apt repo (updated with `apt upgrade`):

```sh
sudo install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://santiagofr1.github.io/apt/key.asc | sudo gpg --dearmor -o /etc/apt/keyrings/santiagofr1.gpg
echo "deb [signed-by=/etc/apt/keyrings/santiagofr1.gpg] https://santiagofr1.github.io/apt stable main" | sudo tee /etc/apt/sources.list.d/santiagofr1.list
sudo apt update
sudo apt install vynote
```

Or by downloading the `.deb` from the [latest release](https://github.com/santiagofr1/Vynote/releases/latest):

```sh
sudo apt install ./vynote_<version>_amd64.deb
```

Then open it from the applications menu or with `vynote`.

### On Windows

Download `Vynote-v<version>-windows-setup.exe` from the [latest release](https://github.com/santiagofr1/Vynote/releases/latest)
and run it (Windows 10 or 11, 64-bit). It installs to `Program Files\Vynote`, creates a Start menu shortcut (and a
desktop one if you choose), and uninstalls from **Installed apps**. The installer comes out
a few minutes after the APK. No background sync (same as Linux); Google login opens your browser.

Windows builds are being set up for free code signing through the SignPath Foundation program (see the
[code signing policy](docs/CODE_SIGNING.md)). Until then the installer is not signed: Windows SmartScreen may warn you, so
pick **More info** and then **Run anyway**.

### From the source

You need [Flutter](https://flutter.dev) on the *stable* channel:

```sh
git clone https://github.com/santiagofr1/Vynote
cd Vynote
flutter pub get
flutter run                # on a connected tablet or emulator
flutter build apk          # builds the APK into build/app/outputs/flutter-apk/
```

To build for the tablet you also need the Android SDK and JDK 21. The full steps are in
[CONTRIBUTING.md](CONTRIBUTING.md).

## Usage

- **Write** with the pen. Your finger scrolls the page and pinches to zoom; lock the zoom if it gets in the way.
- **Erase** by holding the pen button while you go over the ink.
- **Type** with the keyboard icon in the toolbar.
- **Add a page** by dragging up past the end of the last one and holding until the circle fills.
- **On the PC**, hold Ctrl and turn the mouse wheel to zoom; the wheel alone scrolls.
- **Organize** from the library: **+** creates a notebook or a folder, and pressing and holding one gives you
  **Move to…**, **Export** and more.
- **Settings** (in the library's ⋮ menu) has the app language, the handwriting language and the version.

## Compatibility

Vynote was tested on a **Samsung Galaxy Tab S6 Lite (SM-P620) with Android 16** and the S Pen.

It should work on other Android tablets with an active pen, like the Galaxy Tab S line or tablets with USI pens, but we
haven't tested those yet. If you have one and try it, let us know in an issue: it really helps to know what works and
what doesn't.

## Contributing

Vynote is **free software** under the GPL v3 or later. You can use, copy, modify and redistribute it, as long as
whatever you distribute stays free.

Free software works because people dive in. You don't need to be a Flutter expert or ask for permission:

- **Fork it** and make your own version: another palette, other pen tips, another page style. If something cool comes out of it, tell us.
- **Send a PR**, however small. Fixing a text, adding a background or running a test counts too.
- **Open an issue** if something doesn't work on your tablet or with your pen. With so many different models and brands,
  your report is what makes it work for everyone.
- **Suggest ideas**: [New issue](https://github.com/santiagofr1/Vynote/issues/new/choose) has templates for reporting
  a bug and proposing an improvement.

Some good first contributions:

- [ ] Try Vynote on another tablet or with another pen (USI, newer Galaxy Tab S) and report what works
- [ ] Translate Vynote into your language (one `.arb` file in `lib/l10n/`; see [CONTRIBUTING.md](CONTRIBUTING.md))
- [ ] New page backgrounds or templates (`lib/core/domain/paper_layout.dart`, `lib/shared/widgets/backgrounds.dart`)
- [ ] New pen tips (`lib/core/domain/tools.dart`, drawing in `lib/core/domain/stroke_mesh.dart`)
- [ ] PC app: Linux (.deb) and Windows (.exe) are already there; macOS is missing, along with mouse and graphics tablet input, shortcuts and packaging
- [ ] More pure-logic tests in `test/`

The contributing guide is in [CONTRIBUTING.md](CONTRIBUTING.md).

## Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io/), certificate by
[SignPath Foundation](https://signpath.org/). Roles, what gets signed and how: [CODE_SIGNING.md](docs/CODE_SIGNING.md).

## License

[GPL v3 or later](LICENSE) © 2026 Santiago Frances. You may use, study, modify and redistribute the code. If you
distribute a modified version, it must use the same license and ship its source code.
