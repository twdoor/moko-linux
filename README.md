# Moko Linux installer

> **Unofficial port.** I am not affiliated with Moko. This is a temporary solution while we wait for the official Linux release. I am just a fan. Please use at your own risk.

This repo builds a runnable Linux install of **Moko** from the official
Windows installer. It does **not** ship Moko or Electron.

`install.sh` takes the Windows Moko installer (`.exe`), extracts the app
payload, downloads the matching official Linux Electron runtime, applies a
small Linux compatibility patch set to the app bundle, and assembles a local
install you can launch on Linux.

## What the script does

When you run `./install.sh` (or pass the `.exe` path as an argument):

- If launched from a file browser (no terminal), it reopens itself in a
  terminal window.
- Prompts for the Windows installer path in the terminal (you can drag and drop
  the `.exe` into the terminal).
- Extracts the NSIS payload from the Windows installer and reads its Electron
  version.
- Downloads the matching official Linux Electron runtime (`linux-x64`) from the
  Electron releases.
- Extracts `app.asar`, applies the Linux patches (see below), and repacks it
  (keeps the original as `app-original.asar`).
- Assembles the runtime under `opt/moko/electron/` in this directory.
- Installs user-local integration:
  - `~/.local/bin/moko` (symlink to `bin/moko`)
  - `~/.local/share/applications/moko.desktop` (app launcher entry)
  - `~/.local/share/icons/hicolor/256x256/apps/moko.png`

## Linux patches applied to `app.asar`

1. **Float16 canvas upload shim** (prepended to the renderer/worker bundles):
   - Chromium on Linux cannot `copyExternalImageToTexture` from a float16 2D
     canvas into a WebGPU texture.
   - For 8-bit destinations, the shim draws the float16 canvas into a cached
     8-bit scratch canvas (GPU-side), then uses the normal 8-bit copy path.
   - For `rgba16float` destinations, it performs the exact float16 conversion
     via `getImageData(..., {pixelFormat:'rgba-float16'})` + `writeTexture`,
     handling premultiplication, `flipY`, and sub-rect origins.

2. **Input-drain loop patch** (main renderer bundle):
   - When the paint queue was backed up, the input loop `break`ed early,
     dropping queued pointer events (cut-off strokes).
   - Changed that `break` to `continue` so queued input is drained instead.

## Requirements

`bash`, `7z`, `curl` (or `wget`), `python3`, and either `asar` (npm package)
or `npx` (used for `asar extract`/`asar pack`).

## Usage

```bash
./install.sh /path/to/Moko-1.0.0-windows-x64-setup.exe
```

Or run `./install.sh` with no arguments and drag/drop the `.exe` when prompted.

After install:

```bash
moko                 # launch
moko file.psd        # open a document
```

You can also launch Moko from your desktop app launcher (the installed
`moko.desktop` entry).

The launcher auto-selects `--ozone-platform=wayland` when `WAYLAND_DISPLAY` is
set, otherwise `x11`.

## Layout created by the installer

```
opt/moko/electron/            downloaded Linux Electron runtime
  resources/
    app.asar                  patched Moko app payload
    app-original.asar         original unpatched payload
    app.asar.unpacked/        native helpers from the payload
bin/moko                      launcher
share/applications/moko.desktop
share/icons/hicolor/256x256/apps/moko.png
```

## Notes

- The original Windows installer is not modified.
- Moko licensing/sign-in behavior is unchanged (uses the normal Moko profile).
- The downloaded Electron runtime is the official release matching the version
  embedded in the Windows installer.
