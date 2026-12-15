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

- With no arguments, prompts for the Windows installer path. If launched from
  a file browser, it opens a terminal where you can drop the `.exe`.
- With an explicit `.exe` path, runs without prompting or opening a terminal.
- Extracts the NSIS payload from the Windows installer and reads its Electron
  version.
- Downloads the matching official Linux Electron runtime (`linux-x64`) from the
  Electron releases.
- Extracts `app.asar`, applies the Linux patches (see below), and repacks it
  (keeps the original as `app-original.asar`).
- Assembles the runtime under `opt/moko/electron/` in this directory.
- Installs user-local integration:
  - `~/.local/bin/moko` (symlink to `bin/moko`)
  - `~/.local/share/applications/moko.desktop` (generated from the repository
    entry with the absolute launcher path for both Open and New Window)
  - `~/.local/share/icons/hicolor/256x256/apps/moko.png`

## Linux patches applied to `app.asar`

Tested with Moko 1.0.0 and Electron 43.8.7 on Linux x64. The installer finds
the renderer and worker bundles by name, so their build hashes can change.
If a bundle is missing or ambiguous, or the input patch no longer matches
exactly once, installation stops before replacing the existing runtime.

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

3. **Pen pressure continuity** (main renderer bundle):
   - On Wayland, Electron can report zero pressure when the pen moves at
     constant pressure, including at full pressure. This can stop a brush
     depositing color mid-stroke.
   - The patch carries forward the last positive pressure for each pen while
     its tip or eraser is down. Lifting the pen, cancelling the stroke, or
     switching away from the window clears the saved pressure.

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

The launcher selects Wayland when `WAYLAND_DISPLAY` is set and X11 otherwise.
With the NVIDIA kernel module loaded, the Wayland launcher selects Vulkan
for ANGLE only. Forcing Vulkan compositing on Wayland can leave the splash
screen visible after startup. On X11 the launcher also enables Chromium's
Vulkan integration for WebGPU.

The launcher leaves Electron's sandbox settings at their defaults. On Fedora
45 with an NVIDIA GTX 1650, the renderer ran with a seccomp filter on both
Wayland and Xwayland. The GPU process ran without a seccomp filter.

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
