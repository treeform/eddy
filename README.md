![A note open in Eddy](docs/eddyBanner.png)

# Eddy

A small, single-window plain text editor for macOS, Linux and Windows.

[![Github Actions](https://github.com/treeform/eddy/actions/workflows/build.yml/badge.svg)](https://github.com/treeform/eddy/actions/workflows/build.yml)
![GitHub release](https://img.shields.io/github/v/release/treeform/eddy)
![GitHub stars](https://img.shields.io/github/stars/treeform/eddy)
![GitHub license](https://img.shields.io/github/license/treeform/eddy)
![GitHub issues](https://img.shields.io/github/issues/treeform/eddy)

`nimby install https://github.com/treeform/eddy.git`

[API reference](https://treeform.github.io/eddy/)

## About

Eddy opens directly into a blank page. Open a file from the File menu,
drop one on the window or pass a path on the command line. Eddy asks
before discarding unsaved work.

Eddy uses [Silky](https://github.com/treeform/silky) for the editor and
[Windy](https://github.com/treeform/windy) for the desktop window. Its
single-document layout and search bar are inspired by Moon Edit.
The executable includes both fonts and needs no separate data directory.

> **AI disclaimer. Much of this project was AI generated.**

## Build and run

Use Nim 2.2.4 or newer and [Nimby](https://github.com/treeform/nimby).
Start in an empty workspace. Linux uses Zenity for Open and Save As.

```sh
git clone https://github.com/treeform/eddy.git
nimby create
nimby sync eddy/nimby.lock
cd eddy
nim c -d:release --outdir:bin src/eddy.nim
bin/eddy README.md
```

On macOS, `tools/build_macos.sh` builds and signs `bin/Eddy.app` locally.

## Editing

Use Command on macOS in place of Ctrl.

| Shortcut | Action |
| --- | --- |
| Ctrl+N, Ctrl+O | New, Open |
| Ctrl+S, Ctrl+Shift+S | Save, Save As |
| Ctrl+Z, Ctrl+Shift+Z | Undo, Redo |
| Ctrl+X, Ctrl+C, Ctrl+V, Ctrl+A | Cut, Copy, Paste, Select All |
| Ctrl+F, Ctrl+H | Find, Replace |
| F3, Shift+F3 | Next match, Previous match |
| Escape | Dismiss a menu, search bar or prompt |
| Ctrl+W, Ctrl+Q | Close the editor |

Search is literal, case-sensitive and wraps at the end. Toggle word wrap
from View or the status bar. Tabs display as four spaces. Eddy opens UTF-8
files up to 2 MiB, preserves an optional byte order mark and saves using
the first line ending found. New files use LF.

## Testing and screenshots

```sh
nim check src/eddy.nim
nim r tests/tests.nim
bin/eddy --hidden --screenshot preview.png README.md
```

The tests run Silky with simulated keyboard and mouse input. Screenshot
mode uses a hidden Windy window and the real OpenGL renderer. It writes
one PNG and exits. It needs a desktop graphics context. Use `--hidden`
alone to draw one frame without saving an image.

## Fonts

JuliaMono and Rubik are distributed under the SIL Open Font License.
Their licenses are in [data](data/).
