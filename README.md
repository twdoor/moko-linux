# Moko for Linux

Run [Moko](https://moko.art/) on a 64-bit Intel or AMD Linux PC (x86_64).

**Unofficial fan project.** I’m independent of Moko. This is a temporary workaround while we wait for the official Linux release. Use it at your own risk.

## Install

1. **Open a terminal**, paste this command and press Enter. Run it as your usual user, without `sudo`.

   ```bash
   curl -fsSL https://raw.githubusercontent.com/twdoor/moko-linux/master/get.sh | bash
   ```

2. Choose **Install Moko**, then **Download and install**. Setup fetches the Windows x64 installer from [Cubebrush](https://cubebrush.co/apps/moko/download), extracts it without running it, and deletes the temporary download when done.
3. **Open Moko** from your applications menu when setup finishes. Sign in with your Moko account.

Use **↑** and **↓** to move, **Enter** to select, **Esc** to go back, or **q** to quit.

**Already have the installer, or the download failed?** Choose **Install from file**. Pick a Moko `.exe` from Downloads or choose **Paste a path** and drag the file into the terminal. Setup leaves your copy unchanged.

The command downloads and runs [this installer](get.sh) from GitHub. It needs an internet connection even with a local `.exe`. If setup lists missing packages, run the command it prints, then repeat step 1.

<details>
<summary>Prefer to run the setup script from a ZIP?</summary>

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

## Update or remove

Save your work, quit Moko, and run the [install command](#install) again. The menu detects the copy in `~/.local/share/moko-linux`.

- **Update Moko** checks the official Windows download. If the version matches, choose **Reinstall** to refresh the Linux fixes and launcher. You can also use **Install from file** to select a specific version.
- **Remove Moko** asks for confirmation before removing the app, launcher, menu entry, icon, and thumbnail support. Your drawings, Moko profile, and personal downloads stay in place.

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

## Troubleshooting

**GPU acceleration is off or drawing is slow.** Moko paints with WebGPU, which runs on Vulkan. On Wayland, Chromium’s GPU sandbox can block the Vulkan driver on Fedora-based systems such as Bazzite, and its blocklist turns off the GL/Vulkan link WebGPU needs on AMD GPUs. The launcher already sets the switches that work around both. If Moko still reports software rendering, quit it and try these commands in a terminal, in order.

1. Force WebGPU’s GL/Vulkan interop on Wayland:

   ```bash
   ~/.local/bin/moko --ozone-platform=wayland --use-angle=vulkan --enable-features=ForceEnableWebGpuInterop
   ```

2. If it still uses the CPU, turn off the GPU sandbox for this launch:

   ```bash
   ~/.local/bin/moko --ozone-platform=wayland --use-angle=vulkan --enable-features=ForceEnableWebGpuInterop --disable-gpu-sandbox
   ```

3. If Wayland still fails, try X11:

   ```bash
   ~/.local/bin/moko --ozone-platform=x11 --enable-features=Vulkan,DefaultANGLEVulkan,VulkanFromANGLE --disable-gpu-sandbox
   ```

`--disable-gpu-sandbox` lowers the isolation of Moko’s GPU process, so use it only if the earlier commands don’t work. Arguments after `moko` come later and override the launcher’s defaults. A second `--enable-features` replaces the launcher’s one, so repeat the features shown above.

The `--ozone-platform=wayland is not compatible with Vulkan` line Chromium prints is expected on Wayland and doesn’t mean WebGPU is off.

**Still no GPU?** Check what Moko logged about WebGPU:

```bash
grep '"topic\":\"webgpu' ~/.config/Mokobrush/logs/app.log | tail -3
```

It shows whether WebGPU found no GPU (`no-adapter`), is unavailable (`no-webgpu`), started in software mode, or failed with an error. If `vulkaninfo --summary` doesn’t list your GPU, the problem is in the driver or distro rather than Moko.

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

**Unsupported version?** Tested with Moko 1.0.0 and Electron 43.8.7. If a new build changes the code the patches need, setup stops before replacing the installed app.

<details>
<summary>How it works</summary>

This repository ships neither Moko nor Electron. [Setup](install.sh) extracts the Windows installer locally, downloads the matching Linux Electron runtime from GitHub, checks its SHA-256 checksum, and adds a launcher and menu entry for your user. The original `.exe` stays unchanged. Moko handles its usual licensing and sign-in.

The Linux patches address three drawing issues:

- [Canvas uploads](patches/float16.js) handle float16 canvases when copying into WebGPU textures.
- The input loop drains queued pen events to prevent cut-off strokes.
- [Pen pressure](patches/pen-pressure.js) fills in false zero readings while the pen stays down, so holding full pressure keeps depositing color.

The [launcher](bin/moko) picks Wayland when available and X11 otherwise. On Wayland, it selects Vulkan for ANGLE and forces WebGPU’s GL/Vulkan interop on. On X11, it enables Chromium’s Vulkan integration. Without these switches, Moko paints on the CPU: Chromium’s GPU sandbox blocks the Vulkan driver on Fedora-based systems such as Bazzite, and Chromium’s blocklist turns off the interop on AMD GPUs. Forcing Vulkan compositing on Wayland can freeze the splash screen. If the switches aren’t enough, [Troubleshooting](#troubleshooting) lists fallbacks, including turning off the GPU sandbox for a single launch.

The launcher leaves Electron’s sandbox settings alone. In testing on Fedora 45 with a GTX 1650, the renderer used a seccomp filter on Wayland and Xwayland. The GPU process ran without one.

</details>
