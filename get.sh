#!/usr/bin/env bash
# Download the complete installer. Keep stdin for the script until the last line.
set -euo pipefail

install_moko() {
  if (( EUID == 0 )); then
    echo "Run this command as your desktop user, without sudo." >&2
    exit 1
  fi
  if ! command -v tar >/dev/null; then
    echo "Install tar or use the ZIP download at https://github.com/twdoor/moko-linux" >&2
    exit 1
  fi
  work="$(mktemp -d)"
  trap 'rm -rf -- "$work"' EXIT
  echo "Downloading the Moko Linux installer from GitHub…"
  curl -fsSL --retry 2 -o "$work/source.tar.gz" \
    https://codeload.github.com/twdoor/moko-linux/tar.gz/refs/heads/master ||
    { echo "Download failed. Check your connection and try again." >&2; exit 1; }
  tar -xzf "$work/source.tar.gz" -C "$work" --strip-components=1 ||
    { echo "Could not unpack the installer. Please try again." >&2; exit 1; }

  # Never install inside the temporary download, even with an older checkout.
  export TARGET="${TARGET:-$HOME/.local/share/moko-linux}"
  if (( $# )); then
    bash "$work/install.sh" "$@"
  elif { exec 3</dev/tty; } 2>/dev/null; then
    bash "$work/install.sh" <&3
  else
    echo "Paste this command in a terminal, or pass the .exe path after 'bash -s --'." >&2
    exit 1
  fi
}

install_moko "$@"
