# Moko for Linux

Run [Moko](https://moko.art/) on a 64-bit Intel or AMD Linux PC (x86_64).

**Unofficial fan project.** I’m independent of Moko. This is a temporary workaround while we wait for the official Linux release. Use it at your own risk.

## Install

1. **Download the Windows x64 installer** from [Moko](https://moko.art/) and leave the `.exe` in your Downloads folder. You don’t need to run it.
2. **Open a terminal**, paste this command and press Enter. Run it as your usual user, without `sudo`.

   ```bash
   curl -fsSL https://raw.githubusercontent.com/twdoor/moko-linux/master/get.sh | bash
   ```

3. **Choose your file**, then press Enter.
   - **One file listed?** Press Enter to use it.
   - **Several files?** Type the number beside the one you want.
   - **File missing?** Drag the `.exe` into the terminal or paste its path.
4. **Open Moko** from your applications menu when setup finishes. Sign in with your Moko account.

The command downloads and runs [this installer](get.sh) from GitHub. It needs an internet connection. If setup lists missing packages, run the command it prints, then repeat step 2.

<details>
<summary>Prefer to download the installer yourself?</summary>

[Download the project ZIP](https://github.com/twdoor/moko-linux/archive/refs/heads/master.zip), extract it, and open the extracted folder. Right-click inside the folder, choose **Open in Terminal**, and run:

```bash
bash install.sh
```

You can also pass a file directly, for example:

```bash
bash install.sh "$HOME/Downloads/Moko-1.0.0-windows-x64-setup.exe"
```

Keep the extracted files together until setup finishes. You can delete the ZIP and extracted folder afterwards.

</details>

## Desktop integration

Setup installs Moko with its own process name (`moko`) and window icon. It also registers `.moko` drawings so Nautilus and Luciole can show the preview saved inside each file. The thumbnailer runs without starting Moko. If Python Pillow is installed, it scales the preview to the requested size.

If previews are missing, restart the file manager and check that thumbnails are enabled. Setup uses `update-mime-database` from `shared-mime-info` to register the file type. Luciole also needs Bubblewrap to run installed thumbnailers. Drawings without an embedded `preview.png` keep their file icon.

## Sign-in

The launcher checks your session’s D-Bus services each time Moko starts. It prefers Secret Service (including oo7 and GNOME Keyring), then KWallet 6, then KWallet 5. Electron calls the Secret Service backend `gnome-libsecret`, even when oo7 provides it. If you already have a working provider, you don’t need to install another one.

**Moko opens without a sign-in prompt?** Make sure your keyring is running and unlocked. Setup can detect services that start on demand, but it can’t tell whether the keyring is unlocked.

On CachyOS or Arch with Hyprland, quit Moko and run these commands in your desktop session if you have no provider installed.

```bash
sudo pacman -S --needed gnome-keyring libsecret
gnome-keyring-daemon --start --components=secrets
```

Open Moko again and unlock the keyring if prompted. If the problem returns after logging out, configure your session to start GNOME Keyring at login. You don’t need to reinstall Moko.

To override detection, quit Moko and launch it with a specific backend, for example `~/.local/bin/moko --password-store=kwallet6` (use `kwallet5` for Plasma 5). This applies to that launch only. Switching stores may require signing in again. Moko rejects Electron’s `basic_text` backend.

## Help

**Missing a command?** Setup uses Bash, 7-Zip (`7z` or `7zz`), Python 3, and `npx` (included with npm) or `asar`. The quick install also uses curl and tar. If you already downloaded the ZIP, wget can replace curl.

<details>
<summary>Install the required tools on Ubuntu, Debian, Fedora or Arch</summary>

**Ubuntu, Linux Mint or Debian**

```bash
sudo apt install curl tar 7zip python3 npm
```

On older releases where `7zip` is unavailable, use `p7zip-full` instead.

**Fedora**

```bash
sudo dnf install curl tar 7zip python3 npm
```

**Arch or EndeavourOS**

```bash
sudo pacman -S --needed curl tar 7zip python npm
```

</details>

**Can’t find Moko in the menu?** Run `~/.local/bin/moko` in a terminal. You can also run `moko` if `~/.local/bin` is on your PATH.

**Updating or reinstalling?** Save your work, quit Moko, then repeat the install steps with the Windows installer you want to use. The app lives in `~/.local/share/moko-linux`. Setup leaves your drawings and Moko profile alone.

**Unsupported version?** Tested with Moko 1.0.0 and Electron 43.8.7. If a new build changes the code the patches need, setup stops before replacing the installed app.

<details>
<summary>How it works</summary>

This repository ships neither Moko nor Electron. [Setup](install.sh) extracts the Windows installer locally, downloads the matching Linux Electron runtime from GitHub, checks its SHA-256 checksum, and adds a launcher and menu entry for your user. The original `.exe` stays unchanged. Moko handles its usual licensing and sign-in.

The Linux patches address three drawing issues:

- [Canvas uploads](patches/float16.js) handle float16 canvases when copying into WebGPU textures.
- The input loop drains queued pen events to prevent cut-off strokes.
- [Pen pressure](patches/pen-pressure.js) fills in false zero readings while the pen stays down, so holding full pressure keeps depositing color.

The [launcher](bin/moko) picks Wayland when available and X11 otherwise. On NVIDIA, it selects Vulkan for ANGLE on Wayland and also enables Chromium’s Vulkan integration on X11. Forcing Vulkan compositing on Wayland can freeze the splash screen.

Electron keeps its default sandbox settings. In testing on Fedora 45 with a GTX 1650, the renderer used a seccomp filter on Wayland and Xwayland. The GPU process ran without one.

</details>
