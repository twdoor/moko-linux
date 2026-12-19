#!/usr/bin/env bash
# Build a user-local Linux install from the official Moko Windows installer.
set -euo pipefail

SCRIPT="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SCRIPT")"
TARGET="$(readlink -m "${TARGET:-$HOME/.local/share/moko-linux}")"
LOCAL_BIN="$HOME/.local/bin"
LOCAL_APPS="$HOME/.local/share/applications"
LOCAL_ICONS="$HOME/.local/share/icons/hicolor/256x256/apps"
RUNTIME="$TARGET/opt/moko/electron"
WINDOWS_URL="https://cubebrush.co/apps/moko/download/windows"
AGENT="moko-linux/1.0 (+https://github.com/twdoor/moko-linux)"

die() { echo "Moko setup stopped. $*" >&2; exit 1; }
has() { command -v "$1" >/dev/null 2>&1; }

case "${1:-}" in
  -h|--help)
    echo "Usage: ./install.sh [path/to/Moko-setup.exe]"
    echo "Run without arguments to install, update or remove Moko."
    echo "Moko will be installed in $TARGET"
    exit 0 ;;
esac
(( $# <= 1 )) || die 'Give one .exe path. Put quotes around paths with spaces.'

# Only the interactive prompt needs a terminal. An explicit .exe also works
# when invoked from a script with no TTY.
if [ "$#" -eq 0 ] && [ ! -t 0 ] && [ "${MOKO_INSTALL_IN_TERMINAL:-0}" != "1" ]; then
  for t in xdg-terminal-exec ptyxis kgx gnome-terminal konsole xfce4-terminal footclient foot alacritty kitty xterm; do
    command -v "$t" >/dev/null 2>&1 || continue
    case "$t" in
      xdg-terminal-exec) term_args=(--title="Moko Installer" --) ;;
      gnome-terminal)    term_args=(--wait --) ;;
      kgx|ptyxis)        term_args=(--) ;;
      xfce4-terminal)    term_args=(--execute) ;;
      footclient|foot|kitty) term_args=() ;;
      *)                 term_args=(-e) ;;
    esac
    # shellcheck disable=SC2016 # The new terminal expands $1 and $status.
    exec "$t" "${term_args[@]}" bash -c '
      MOKO_INSTALL_IN_TERMINAL=1 bash "$1"
      status=$?
      echo
      read -r -p "Press Enter to close..."
      exit "$status"
    ' _ "$SCRIPT"
  done
  die "no terminal emulator found (run this script from a terminal)"
fi

(( EUID != 0 )) || die "Run this as your desktop user, without sudo."
[[ $(uname -sm) == 'Linux x86_64' ]] || die "This installer needs a 64-bit Intel or AMD Linux PC."

# Accept literal paths, terminal drag-and-drop quoting and local file URLs.
clean_path() {
  python3 - "$1" <<'PY'
import os, shlex, sys
from urllib.parse import unquote, urlsplit

path = sys.argv[1]
if not os.path.isfile(path):
    path = path.strip()
    try:
        parts = shlex.split(path)
    except ValueError:
        parts = []
    if len(parts) == 1 and not os.path.isfile(path):
        path = parts[0]
    if path.startswith('file://'):
        url = urlsplit(path)
        if url.netloc in ('', 'localhost'):
            path = unquote(url.path)
    path = os.path.expanduser(path)
print(os.path.abspath(path) if path else '')
PY
}

# Require the layout produced by this installer, including the original
# archive. Never follow a redirected runtime directory during removal.
is_installed() {
  [[ ! -L "$TARGET/opt" && ! -L "$TARGET/opt/moko" && ! -L "$RUNTIME" &&
     -f "$RUNTIME/resources/app-original.asar" && -f "$RUNTIME/resources/app.asar" &&
     ( -x "$RUNTIME/moko" || -x "$RUNTIME/electron" ) ]]
}

check_running() {
  local binary process
  for binary in "$RUNTIME/moko" "$RUNTIME/electron"; do
    [[ -x "$binary" ]] || continue
    for process in /proc/[0-9]*/exe; do
      if [[ "$process" -ef "$binary" ]]; then
        die "Save your drawings, quit Moko, then run setup again."
      fi
    done
  done
}

lock_setup() {
  if has flock; then
    exec 9<"$TARGET/opt/moko"
    flock -n 9 || die "Another Moko setup is already running. Wait for it to finish."
  fi
}

refresh_desktop() {
  if [[ -d "$HOME/.local/share/mime" ]] && ! update-mime-database "$HOME/.local/share/mime"; then
    echo "Install shared-mime-info to refresh .moko file associations." >&2
  fi
  if has update-desktop-database; then
    update-desktop-database "$LOCAL_APPS" >/dev/null 2>&1 || true
  fi
}

remove_moko() {
  lock_setup
  is_installed || die "Cannot identify a Moko installation in $TARGET."
  check_running
  # The menu entry, file type and thumbnails are shared between targets.
  # Leave them alone if the launcher now points at another installation.
  if [[ -L "$LOCAL_BIN/moko" && $(readlink "$LOCAL_BIN/moko") == "$TARGET/bin/moko" ]]; then
    rm -f -- "$LOCAL_BIN/moko" "$LOCAL_APPS/moko.desktop" "$LOCAL_ICONS/moko.png" \
      "$HOME/.local/share/mime/packages/moko.xml" "$HOME/.local/share/thumbnailers/moko.thumbnailer"
    refresh_desktop
  fi
  rm -rf -- "$RUNTIME"
  # An older setup may live inside the project checkout. Keep its sources.
  if [[ ! -e "$TARGET/install.sh" && ! -L "$TARGET/bin" ]]; then
    rm -f -- "$TARGET/bin/moko" "$TARGET/bin/password-store.sh"
  fi
  rmdir -- "$TARGET/opt/moko" "$TARGET/opt" "$TARGET/bin" "$TARGET" 2>/dev/null || :
  echo "Moko removed. Your drawings and profile are unchanged."
}

ACTION=
EXE=
if (( $# == 0 )); then
  [[ -f "$SCRIPT_DIR/menu.sh" ]] || die "Missing menu.sh. Extract the whole project and try again."
  source "$SCRIPT_DIR/menu.sh"
  choose_action
fi

printf '%sMoko for Linux%s  ·  Unofficial setup\n' "${bold:-}" "${reset:-}"
if [[ $ACTION == remove ]]; then
  remove_moko
  exit 0
fi

for file in install-thumbnails.py bin/moko bin/password-store.sh share/applications/moko.desktop share/icons/hicolor/256x256/apps/moko.png \
            share/mime/packages/moko.xml share/thumbnailers/moko.py patches/desktop.cjs \
            patches/float16.js patches/pen-pressure.js; do
  [[ -f "$SCRIPT_DIR/$file" ]] ||
    die "Missing $file. Download and extract the whole project, or use the curl command in the README."
done

# Report all missing tools at once. Never install system packages automatically.
missing=()
if has 7z; then
  ZIP=7z
elif has 7zz; then
  ZIP=7zz
else
  missing+=(7zip)
fi
has python3 || missing+=(python3)
has curl || has wget || missing+=(curl)
if has asar; then
  ASAR=(asar)
elif has npx && has node; then
  # Older distributions ship Node versions below the requirement for asar 4.
  IFS=. read -r major minor _ <<< "$(node -p 'process.versions.node')"
  if (( major > 22 || (major == 22 && minor >= 12) )); then
    ASAR=(npx --yes --no-progress @electron/asar@4.3.4)
  else
    ASAR=(npx --yes --no-progress @electron/asar@3.4.1)
  fi
else
  missing+=(npm)
fi
if (( ${#missing[@]} )); then
  echo "Missing packages: ${missing[*]}" >&2
  if has apt-get; then
    manager="sudo apt install"
  elif has dnf; then
    manager="sudo dnf install"
  elif has pacman; then
    manager="sudo pacman -S"
    missing=("${missing[@]/python3/python}")
  elif has zypper; then
    manager="sudo zypper install"
  else
    die "Install the missing packages with your package manager and try again."
  fi
  echo "Run the following command, then start Moko setup again." >&2
  echo "  $manager ${missing[*]}" >&2
  exit 1
fi

if (( $# )); then
  EXE="$(clean_path "$1")"
  [[ -f "$EXE" ]] || die "File not found: $1"
  [[ "${EXE,,}" == *.exe ]] || die "Choose the Moko Windows installer ending in .exe."
fi
check_running
[[ ! -e "$LOCAL_BIN/moko" || -L "$LOCAL_BIN/moko" ]] ||
  die "$LOCAL_BIN/moko already exists. Move it out of the way first."

# Build beside the final runtime so replacing it only requires renames.
mkdir -p "$TARGET/opt/moko" || die "Cannot write to $TARGET. Check the folder permissions."
lock_setup
WORK="$(mktemp -d "$TARGET/opt/moko/.setup-XXXXXXXX")"
cleanup() {
  local status=$?
  if (( status != 0 )) && [[ -d "$WORK/previous" ]]; then
    if [[ -e "$RUNTIME" ]]; then
      mv -T "$RUNTIME" "$WORK/failed" || {
        echo "Previous installation saved in $WORK/previous" >&2
        return
      }
    fi
    mv -T "$WORK/previous" "$RUNTIME" || {
      echo "Previous installation saved in $WORK/previous" >&2
      return
    }
  fi
  rm -rf -- "$WORK"
}
trap cleanup EXIT
PAYLOAD="$WORK/payload"
APP_DIR="$WORK/app"
ELECTRON_DIR="$WORK/electron"

step=0
total=4
progress() {
  step=$((step+1))
  printf '  %s[%d/%d]%s  %s\n' "${accent:-}" "$step" "$total" "${reset:-}" "$1"
}

download() {
  local url=$1 destination=$2
  if has curl; then
    local meter=--progress-bar
    [[ -t 2 && $destination != */SHASUMS256.txt ]] || meter=--silent
    curl -fSL --proto '=https' "$meter" --retry 2 -A "$AGENT" -o "$destination" "$url"
  else
    wget --https-only -nv -U "$AGENT" -O "$destination" "$url"
  fi
}

if [[ $ACTION == download ]]; then
  total=5
  progress "Downloading the Windows x64 installer from Cubebrush…"
  EXE="$WORK/Moko-setup.exe"
  if ! download "$WINDOWS_URL" "$EXE" || [[ $(head -c 2 "$EXE") != MZ ]]; then
    die "Download failed. Get the Windows .exe at https://cubebrush.co/apps/moko/download and choose Install from file."
  fi
fi

filename=${EXE##*/}
progress "Opening ${filename//[[:cntrl:]]/?}…"
"$ZIP" x "$EXE" -y -o"$PAYLOAD" > /dev/null 2>&1 ||
  die "Cannot open this file. Download the Moko Windows x64 installer again."
NESTED="$(find "$PAYLOAD" -type f -name 'app-*.7z' -print -quit)"
[[ -n "$NESTED" ]] || die "This .exe does not contain a Moko app. Choose the Windows x64 setup file."
"$ZIP" x "$NESTED" -y -o"$PAYLOAD" >/dev/null ||
  die "The installer could not be unpacked. Check free space and download it again."
[[ -f "$PAYLOAD/version" && -f "$PAYLOAD/resources/app.asar" ]] ||
  die "This installer format is unsupported. Check the supported version in the README."
VER="$(tr -d '[:space:]' < "$PAYLOAD/version")"
[[ "$VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[a-zA-Z0-9.-]+)?$ ]] ||
  die "Cannot identify the Electron version in this installer."

progress "Applying Linux drawing and tablet fixes…"
"${ASAR[@]}" extract "$PAYLOAD/resources/app.asar" "$APP_DIR" ||
  die "Cannot unpack Moko. Check that npm can reach the internet and that you have free space."

# The build hashes change between releases. Require one bundle for each role
# and a unique input loop match before replacing the installed runtime.
python3 - "$APP_DIR/dist/assets" "$SCRIPT_DIR/patches/float16.js" "$SCRIPT_DIR/patches/pen-pressure.js" <<'PY'
from pathlib import Path
import sys

assets = Path(sys.argv[1])
shim = Path(sys.argv[2]).read_bytes() + b'\n'
for name in ('main', 'mokoNative.worker', 'psdExport.worker'):
    pattern = f'{name}-*.js'
    matches = [p for p in assets.glob(pattern) if p.is_file()]
    if len(matches) != 1:
        raise SystemExit(f'Expected one dist/assets/{pattern}, found {len(matches)}. '
                         'This Moko build may be unsupported.')
    bundle = matches[0]
    source = bundle.read_bytes()
    if name == 'main':
        # Drain queued input when the paint queue is backed up.
        old = b'this.tCapTicks++;break'
        if source.count(old) != 1:
            raise SystemExit(f'Expected exactly one input-drain pattern in {bundle.name}. '
                             'This Moko build may be unsupported.')
        source = source.replace(old, b'this.tCapTicks++;continue')
        # Install the capture listeners before Moko registers its input handlers.
        source = Path(sys.argv[3]).read_bytes() + b'\n' + source
    bundle.write_bytes(shim + source)
PY

# Append after the main module has configured its identity and before app.ready.
[[ -f "$APP_DIR/app/launch.cjs" ]] || die "Cannot find the Moko app launcher."
printf '\n' >> "$APP_DIR/app/launch.cjs"
cat "$SCRIPT_DIR/patches/desktop.cjs" >> "$APP_DIR/app/launch.cjs"

mv "$PAYLOAD/resources/app.asar" "$PAYLOAD/resources/app-original.asar"
"${ASAR[@]}" pack "$APP_DIR" "$PAYLOAD/resources/app.asar" ||
  die "Cannot save the patched app. Check free disk space and try again."

progress "Downloading and verifying Electron $VER…"
BASE="https://github.com/electron/electron/releases/download/v$VER"
ARCHIVE="electron-v$VER-linux-x64.zip"
if ! download "$BASE/$ARCHIVE" "$WORK/$ARCHIVE" || ! download "$BASE/SHASUMS256.txt" "$WORK/SHASUMS256.txt"; then
  die "Could not download Electron $VER from GitHub. Check your connection and try again."
fi
(
  cd "$WORK"
  grep -F " *$ARCHIVE" SHASUMS256.txt | sha256sum --check --status
) || die "Electron failed its checksum check. Run setup again to download a fresh copy."

"$ZIP" x "$WORK/$ARCHIVE" -y -o"$ELECTRON_DIR" >/dev/null ||
  die "Cannot unpack Electron. Check free disk space and try again."
chmod +x "$ELECTRON_DIR"/{electron,chrome_crashpad_handler,chrome-sandbox}
mv "$ELECTRON_DIR/electron" "$ELECTRON_DIR/moko"
install -m 644 "$SCRIPT_DIR/share/icons/hicolor/256x256/apps/moko.png" "$ELECTRON_DIR/resources/moko.png"
mv "$PAYLOAD/resources/"* "$ELECTRON_DIR/resources/"

progress "Installing Moko and adding it to your applications…"
check_running
mkdir -p "$LOCAL_BIN" "$LOCAL_APPS" "$LOCAL_ICONS" "$TARGET/bin" ||
  die "Cannot create your application shortcuts. Check the permissions in ~/.local."
if [[ -e "$RUNTIME" ]]; then
  mv -T "$RUNTIME" "$WORK/previous"
fi
mv -T "$ELECTRON_DIR" "$RUNTIME"

if [[ "$SCRIPT_DIR" != "$TARGET" ]]; then
  install -m 644 "$SCRIPT_DIR/bin/password-store.sh" "$TARGET/bin/password-store.sh"
  install -m 755 "$SCRIPT_DIR/bin/moko" "$TARGET/bin/moko"
else
  chmod +x "$TARGET/bin/moko"
fi

# Resolve the launcher outside PATH and the icon for process monitors like
# rproc that skip 256x256 directories when looking up themed icons.
python3 - "$SCRIPT_DIR/share/applications/moko.desktop" "$LOCAL_APPS/moko.desktop" "$LOCAL_BIN/moko" "$LOCAL_ICONS/moko.png" <<'PY'
from pathlib import Path
import sys

template, desktop, launcher, icon = sys.argv[1:]
# Exec quoting is parsed after desktop string escapes.
quoted = ''.join('\\' + c if c in '\\`"$' else c for c in launcher)
quoted = quoted.replace('\\', '\\\\').replace('%', '%%')
entry = Path(template).read_text(encoding='utf-8')
entry = entry.replace('Icon=moko', 'Icon=' + icon.replace('\\', '\\\\'))
Path(desktop).write_text(entry.replace('Exec=moko', f'Exec="{quoted}"'), encoding='utf-8')
PY
install -m 644 "$SCRIPT_DIR/share/icons/hicolor/256x256/apps/moko.png" "$LOCAL_ICONS/moko.png"
ln -sfn "$TARGET/bin/moko" "$LOCAL_BIN/moko"
python3 "$SCRIPT_DIR/install-thumbnails.py" "$HOME/.local/share"
refresh_desktop

echo
echo "Moko is installed. Open your applications menu and search for Moko."
echo "You can also run \"$LOCAL_BIN/moko\" in a terminal."

source "$TARGET/bin/password-store.sh"
moko_password_store >/dev/null
