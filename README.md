# Moko on Linux (user-local install)

This directory contains a self-contained Linux runtime for the Windows Moko
installer (Moko 1.0.0). It is laid out like the current install:

```
moko-linux/
├── opt/moko/electron/      Electron 43.8.7 runtime
│   └── resources/
│       ├── app.asar        patched app payload (shim + input-cap patch)
│       ├── app-original.asar  untouched original payload
│       └── app.asar.unpacked/  native helpers
├── bin/moko               launcher (auto-detects Wayland vs X11)
├── share/applications/moko.desktop
└── share/icons/hicolor/256x256/apps/moko.png
```

## What was patched in `app.asar`

1. **Float16 canvas upload shim** (prepended to the renderer bundle):
   - Chromium on Linux cannot `copyExternalImageToTexture` from any float16 2D
     canvas to a WebGPU texture.
   - For 8-bit destinations, the shim draws the float16 canvas into a cached
     8-bit scratch canvas (GPU-side) and then lets the normal 8-bit copy run.
   - For `rgba16float` destinations, it does the exact float16 conversion via
     `getImageData(..., {pixelFormat:'rgba-float16'})` + `writeTexture`,
     handling premultiplication, `flipY`, and sub-rect origins.

2. **Input-drain loop patch** (in the minified renderer bundle):
   - When the paint queue was backed up, the input loop `break`ed early,
     dropping queued pointer events (cut-off lines).
   - Changed that `break` to `continue`, so input is no longer discarded.

## Rebuilding from the Windows installer

Run `./install.sh` from this directory (or pass the installer path as an
argument). If launched from a file browser, it opens a terminal window
automatically. It then prompts for the .exe path in the terminal (you can
drag and drop the installer onto the terminal), and:

1. extracts the payload embedded in the NSIS/7z installer,
2. downloads the official Linux Electron runtime (same version as the payload),
3. extracts `app.asar`, prepends the float16 canvas upload shim to the
   affected bundles, applies the input-drain patch, and repacks it,
4. reassembles the layout above (the launcher, desktop entry and icon are
   copied from this repository's `bin/` and `share/`), then installs
   user-local integration (`~/.local/bin/moko` symlink, desktop entry, icon).

Requirements: `bash`, `7z`, `curl` (or `wget`), `python3`, and either
`asar` (npm package) or `npx` (used for `asar extract`/`asar pack`).

## Running

```bash
~/Projects/moko-linux/bin/moko            # new window
~/Projects/moko-linux/bin/moko file.psd   # open a document
```

The launcher picks `--ozone-platform=wayland` when `WAYLAND_DISPLAY` is set,
otherwise `--ozone-platform=x11`.

## Notes

- The original payload is preserved as `app-original.asar`.
- The Windows installer remains untouched at `~/Downloads/Moko-1.0.0-windows-x64-setup.exe`.
- Licensing is unchanged: the account is signed in (trial) and used from the normal profile.
