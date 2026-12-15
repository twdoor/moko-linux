#!/usr/bin/env bash
# install.sh - build the Moko Linux runtime from the official Windows installer.
#
# Usage:
#   ./install.sh [path/to/Moko-1.0.0-windows-x64-setup.exe]
#
# With no argument the installer path is requested interactively
# (zenity dialog if available, otherwise a stdin prompt).
#
# What it does:
#   1. extracts the payload embedded in the NSIS/7z installer
#   2. downloads the official Linux Electron runtime (same version as the payload)
#   3. extracts app.asar, applies the Linux compatibility patches
#      (float16 canvas upload shim + input-drain fix), and repacks it
#   4. assembles the runtime layout (opt/moko/electron, bin/moko,
#      share/applications/moko.desktop, share/icons/...), using the
#      launcher and desktop files from the repository this script lives in.
#
# Requirements: bash, 7z, curl (or wget), python3, and either `asar`
# (npm package) or `npx` (used for asar extract/pack).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="${TARGET:-$SCRIPT_DIR}"

die() { echo "install.sh: error: $*" >&2; exit 1; }

# If launched from a file browser (no TTY), re-open in a terminal so the user
# can see output and drag-and-drop the installer path.
if [ ! -t 0 ] && [ "${MOKO_INSTALL_IN_TERMINAL:-0}" != "1" ]; then
  script="$(readlink -f "${BASH_SOURCE[0]}")"
  term_cmd=()
  for t in xdg-terminal-exec ptyxis kgx gnome-terminal konsole xfce4-terminal footclient foot alacritty kitty xterm; do
    if command -v "$t" >/dev/null 2>&1; then
      case "$t" in
        xdg-terminal-exec) term_cmd=("$t" --title="Moko Installer" -- bash -c 'MOKO_INSTALL_IN_TERMINAL=1 "$1" "$@"; ec=$?; echo; read -r -p "Press Enter to close..."; exit $ec' _ "$script" "$@") ;;
        gnome-terminal)    term_cmd=("$t" --wait -- bash -c 'MOKO_INSTALL_IN_TERMINAL=1 "$1" "$@"; ec=$?; echo; read -r -p "Press Enter to close..."; exit $ec' _ "$script" "$@") ;;
        kgx|ptyxis)        term_cmd=("$t" -- bash -c 'MOKO_INSTALL_IN_TERMINAL=1 "$1" "$@"; ec=$?; echo; read -r -p "Press Enter to close..."; exit $ec' _ "$script" "$@") ;;
        konsole)           term_cmd=("$t" --noclose -e bash -c 'MOKO_INSTALL_IN_TERMINAL=1 "$1" "$@"; ec=$?; echo; read -r -p "Press Enter to close..."' _ "$script" "$@") ;;
        xfce4-terminal)    term_cmd=("$t" --hold -e "bash -c 'MOKO_INSTALL_IN_TERMINAL=1 \"$1\" \"\$@\"; ec=\$?; echo; read -r -p \"Press Enter to close...\"; exit \$ec' _ \"$script\" \"$@\"") ;;
        xterm)             term_cmd=("$t" -hold -e bash -c 'MOKO_INSTALL_IN_TERMINAL=1 "$1" "$@"; ec=$?; echo; read -r -p "Press Enter to close..."' _ "$script" "$@") ;;
        *)                 term_cmd=("$t" -e bash -c 'MOKO_INSTALL_IN_TERMINAL=1 "$1" "$@"; ec=$?; echo; read -r -p "Press Enter to close..."; exit $ec' _ "$script" "$@") ;;
      esac
      break
    fi
  done
  if [ ${#term_cmd[@]} -eq 0 ]; then
    die "no terminal emulator found (run this script from a terminal)"
  fi
  exec "${term_cmd[@]}"
fi

# --- locate the installer (interactive) -------------------------------------
clean_path() {
  local p="$1"
  # trim leading/trailing whitespace
  p="${p#"${p%%[![:space:]]*}"}"
  p="${p%"${p##*[![:space:]]}"}"
  # strip surrounding quotes (from drag-and-drop / manual quoting)
  if [[ "$p" == \"*\" ]]; then p="${p#\"}"; p="${p%\"}"; fi
  if [[ "$p" == \'*\' ]]; then p="${p#\'}"; p="${p%\'}"; fi
  # if path exists as-is, keep it; otherwise try unescaping drag-and-drop escapes
  if [ ! -e "$p" ] && [[ "$p" == *\\* ]]; then
    local unescaped
    unescaped="$(printf '%b' "$p" 2>/dev/null || true)"
    if [ -n "$unescaped" ] && [ -e "$unescaped" ]; then
      p="$unescaped"
    else
      # common drag-and-drop form: backslash-escaped spaces/special chars
      local u="$p"
      u="${u//\\ / }"; u="${u//\\(/(}"; u="${u//\\)/)}"; u="${u//\\&/&}"; u="${u//\\'/\'}"
      if [ -e "$u" ]; then p="$u"; fi
    fi
  fi
  printf '%s' "$p"
}

if [ "$#" -ge 1 ]; then
  EXE="$1"
else
  echo "Drag and drop the Moko Windows installer (.exe) here, then press Enter."
  echo "(Or type/paste the path manually.)"
  read -r -p "> " EXE
fi
EXE="$(clean_path "${EXE:-}")"
[ -n "$EXE" ] || die "no installer path given"
[ -f "$EXE" ] || die "not a file: $EXE"
case "$EXE" in
  *.exe) ;;
  *) die "not an .exe file: $EXE" ;;
esac

command -v 7z >/dev/null 2>&1 || die "7z is required"
command -v python3 >/dev/null 2>&1 || die "python3 is required"
command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || die "curl or wget is required"

# asar for extract/pack of app.asar
if command -v asar >/dev/null 2>&1; then
  ASAR=(asar)
elif command -v npx >/dev/null 2>&1; then
  ASAR=(npx --yes asar)
else
  die "asar not found (need the 'asar' npm package or npx)"
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp/opencode}/moko-install.XXXXXX" 2>/dev/null || mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# --- extract the payload embedded in the NSIS installer ------------------
PAYLOAD="$WORK/payload"
mkdir -p "$PAYLOAD"
echo "==> Extracting installer payload..."
7z x "$EXE" -y -o"$PAYLOAD" >/dev/null 2>&1

NESTED="$(find "$PAYLOAD" -name 'app-*.7z' -print -quit || true)"
[ -n "$NESTED" ] || die "could not find the embedded payload archive (app-*.7z)"
REL="${NESTED#"$PAYLOAD"/}"
( cd "$PAYLOAD" && 7z x "$REL" -y ) >/dev/null 2>&1

[ -f "$PAYLOAD/version" ] || die "payload version file not found"
VER="$(tr -d '[:space:]' < "$PAYLOAD/version")"
[ -n "$VER" ] || die "could not determine the Electron version from the payload"
echo "==> Payload Electron version: $VER"

# --- download the official Linux Electron runtime --------------------------
echo "==> Downloading Electron ${VER} runtime..."
ELECTRON_ZIP="$WORK/electron.zip"
if command -v curl >/dev/null 2>&1; then
  curl -fsSL -o "$ELECTRON_ZIP" \
    "https://github.com/electron/electron/releases/download/v${VER}/electron-v${VER}-linux-x64.zip"
else
  wget -q -O "$ELECTRON_ZIP" \
    "https://github.com/electron/electron/releases/download/v${VER}/electron-v${VER}-linux-x64.zip"
fi
ELECTRON_DIR="$WORK/electron"
mkdir -p "$ELECTRON_DIR"
if command -v unzip >/dev/null 2>&1; then
  unzip -q "$ELECTRON_ZIP" -d "$ELECTRON_DIR"
else
  python3 - "$ELECTRON_ZIP" "$ELECTRON_DIR" <<'PY'
import sys, zipfile
zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])
PY
fi

# --- extract app.asar and apply the patches -------------------------------
APP_STAGE="$WORK/app-stage"
cp -a "$PAYLOAD/resources" "$APP_STAGE"
APP_ASAR="$APP_STAGE/app.asar"
[ -f "$APP_ASAR" ] || die "payload has no app.asar"
APP_DIR="$WORK/app"
mkdir -p "$APP_DIR"
echo "==> Extracting app.asar"
"${ASAR[@]}" extract "$APP_ASAR" "$APP_DIR"

# The float16 canvas upload shim, prepended to the affected bundles.
SHIM_FILE="$WORK/shim.js"
cat > "$SHIM_FILE" <<'SHIM_EOF'
/* Moko Linux float16-canvas upload shim (renderer side).
 *
 * Chromium on Linux cannot copy a float16 2D canvas into a WebGPU texture
 * ("Failed to copy content from external image"). Copying through an 8-bit
 * scratch canvas is done on the GPU and works, so 8-bit destinations take
 * that path. rgba16float destinations keep the exact float16 conversion.
 */
(() => {
  if (globalThis.__mokoF16ShimInstalled) return;
  globalThis.__mokoF16ShimInstalled = true;



  const isF16Canvas = (s) => {
    if (!s || !s.getContext) return null;
    const isCanvas = (typeof HTMLCanvasElement !== 'undefined' && s instanceof HTMLCanvasElement) ||
      (typeof OffscreenCanvas !== 'undefined' && s instanceof OffscreenCanvas);
    if (!isCanvas) return null;
    try {
      const ctx = s.getContext('2d');
      if (!ctx || !ctx.getContextAttributes) return null;
      const attrs = ctx.getContextAttributes();
      return attrs && attrs.colorType === 'float16' ? {ctx, attrs} : null;
    } catch { return null; }
  };

  const sizeOf = (size) => {
    if (!size) return null;
    if (Array.isArray(size)) return {w: size[0], h: size[1], d: size[2] ?? 1};
    return {w: size.width, h: size.height, d: size.depthOrArrayLayers ?? 1};
  };

  // Reusable 8-bit canvases for the GPU-side conversion, one per size.
  const scratch = new Map();
  const scratchFor = (w, h) => {
    const key = w + 'x' + h;
    let entry = scratch.get(key);
    if (entry) return entry;
    const canvas = typeof document !== 'undefined'
      ? document.createElement('canvas')
      : new OffscreenCanvas(w, h);
    if (canvas.width !== w) canvas.width = w;
    if (canvas.height !== h) canvas.height = h;
    const ctx = canvas.getContext('2d', {alpha: true, colorSpace: 'srgb'});
    entry = {canvas, ctx};
    if (scratch.size > 8) {
      const first = scratch.keys().next().value;
      scratch.delete(first);
    }
    scratch.set(key, entry);
    return entry;
  };

  const install = () => {
    if (typeof GPUQueue === 'undefined' || !GPUQueue.prototype) return false;
    const proto = GPUQueue.prototype;
    const orig = proto.copyExternalImageToTexture;
    if (!orig) return false;
    if (orig.__mokoF16Shim) return true;

    const shim = function (copy, dest, size) {
      let info;
      try { info = isF16Canvas(copy && copy.source); } catch { info = null; }
      if (!info || !dest || !dest.texture) return orig.apply(this, arguments);
      const format = dest.texture.format;
      const is8 = format === 'rgba8unorm' || format === 'rgba8unorm-srgb' ||
        format === 'bgra8unorm' || format === 'bgra8unorm-srgb';
      const is16 = format === 'rgba16float';
      if (!is8 && !is16) return orig.apply(this, arguments);

      const dim = sizeOf(size);
      if (!dim || !dim.w || !dim.h || dim.d !== 1) return orig.apply(this, arguments);

      const srcColor = (info.attrs.colorSpace || 'srgb');
      const dstColor = (dest.colorSpace || 'srgb');
      if (srcColor !== dstColor) return orig.apply(this, arguments);
      if (dest.premultipliedAlpha === false) return orig.apply(this, arguments);

      const origin = copy.origin || {x: 0, y: 0};

      if (is8) {
        // GPU-side path: draw the float16 canvas into an 8-bit canvas, then let
        // Chromium perform its normal (working) 8-bit external-image copy.
        try {
          const {canvas, ctx} = scratchFor(dim.w, dim.h);
          ctx.clearRect(0, 0, dim.w, dim.h);
          ctx.drawImage(copy.source, origin.x, origin.y, dim.w, dim.h, 0, 0, dim.w, dim.h);
          return orig.call(this, {
            source: canvas,
            origin: {x: 0, y: 0},
            flipY: copy.flipY === true,
          }, dest, [dim.w, dim.h, 1]);
        } catch (e) {
          try { console.warn('[moko-f16-shim] 8-bit fast path failed:', e && e.message || e); } catch {}
          return orig.apply(this, arguments);
        }
      }

      // rgba16float: exact CPU conversion (float16 canvas copies are broken).
      try {
        const image = info.ctx.getImageData(origin.x, origin.y, dim.w, dim.h, {pixelFormat: 'rgba-float16'});
        const src = image.data;
        const premul = dest.premultipliedAlpha === true;
        const flipY = copy.flipY === true;
        let out = src;
        if (premul) {
          for (let i = 0; i < out.length; i += 4) {
            const a = out[i + 3];
            if (a !== 1) { out[i] *= a; out[i + 1] *= a; out[i + 2] *= a; }
          }
        }
        if (flipY) {
          const flipped = new Float16Array(out.length);
          const row = dim.w * 4;
          for (let y = 0; y < dim.h; y++) {
            flipped.set(out.subarray((dim.h - 1 - y) * row, (dim.h - y) * row), y * row);
          }
          out = flipped;
        }
        const dstOrigin = dest.origin || {x: 0, y: 0, z: 0};
        this.writeTexture(
          {texture: dest.texture, mipLevel: dest.mipLevel || 0, origin: dstOrigin, aspect: dest.aspect || 'all'},
          out,
          {bytesPerRow: dim.w * 8, rowsPerImage: dim.h},
          [dim.w, dim.h, 1]
        );
        return;
      } catch (e) {
        try { console.warn('[moko-f16-shim] fallback:', e && e.message || e); } catch {}
        return orig.apply(this, arguments);
      }
    };
    shim.__mokoF16Shim = true;
    proto.copyExternalImageToTexture = shim;
    return true;
  };

  if (!install()) {
    const timer = setInterval(() => { if (install()) clearInterval(timer); }, 5);
    setTimeout(() => clearInterval(timer), 20000);
  }
})();
SHIM_EOF

BUNDLES=(
  "dist/assets/main-DEomuJlb.js"
  "dist/assets/mokoNative.worker-CK0mxWsd.js"
  "dist/assets/psdExport.worker-Bm7j-GPL.js"
)
for rel in "${BUNDLES[@]}"; do
  f="$APP_DIR/$rel"
  [ -f "$f" ] || die "expected bundle not found in app.asar: $rel"
  { cat "$SHIM_FILE"; printf '\n'; cat "$f"; } > "$f.new" && mv "$f.new" "$f"
done

# Input-drain loop patch: when the paint queue is backed up, the input loop
# used to `break`, dropping queued pointer events (cut-off lines).
# Change that `break` to `continue` so input is no longer discarded.
python3 - "$APP_DIR/dist/assets/main-DEomuJlb.js" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
old = 'this.tCapTicks++;break'
new = 'this.tCapTicks++;continue'
if s.count(old) != 1:
    raise SystemExit('input-drain pattern not found exactly once in %s' % p)
open(p, 'w', encoding='utf-8').write(s.replace(old, new))
PY

for rel in "${BUNDLES[@]}"; do
  grep -q 'mokoF16ShimInstalled' "$APP_DIR/$rel" || die "float16 shim missing from $rel"
done
grep -q 'tCapTicks++;continue' "$APP_DIR/dist/assets/main-DEomuJlb.js" \
  || die "input-drain patch missing from dist/assets/main-DEomuJlb.js"

echo "==> Packing patched app.asar"
PATCHED_ASAR="$WORK/app-patched.asar"
"${ASAR[@]}" pack "$APP_DIR" "$PATCHED_ASAR"

# --- assemble the runtime layout -------------------------------------------
echo "==> Assembling runtime in $TARGET"
ELECTRON_TARGET="$TARGET/opt/moko/electron"
rm -rf "$ELECTRON_TARGET"
mkdir -p "$ELECTRON_TARGET"
cp -a "$ELECTRON_DIR/." "$ELECTRON_TARGET/"
# The Linux Electron runtime ships a few executables; make sure they stay
# runnable (unzip/python may not preserve the modes from the zip).
chmod +x "$ELECTRON_TARGET/electron" \
  "$ELECTRON_TARGET/chrome_crashpad_handler" "$ELECTRON_TARGET/chrome-sandbox" \
  "$ELECTRON_TARGET/libEGL.so" "$ELECTRON_TARGET/libffmpeg.so" \
  "$ELECTRON_TARGET/libGLESv2.so" "$ELECTRON_TARGET/libvk_swiftshader.so" \
  "$ELECTRON_TARGET/libvulkan.so.1" 2>/dev/null || true

mkdir -p "$TARGET/opt/moko/electron/resources"
cp -a "$PAYLOAD/resources/." "$TARGET/opt/moko/electron/resources/"
cp "$PATCHED_ASAR" "$TARGET/opt/moko/electron/resources/app.asar"
cp "$PAYLOAD/resources/app.asar" "$TARGET/opt/moko/electron/resources/app-original.asar"

# Launcher, desktop entry and icon (from the repository this script lives in).
copy_file() {
  local src="$1" dst="$2"
  [ -f "$src" ] || die "missing $src"
  if [ "$src" != "$dst" ]; then
    cp -f "$src" "$dst"
  fi
}
mkdir -p "$TARGET/bin" "$TARGET/share/applications" "$TARGET/share/icons/hicolor/256x256/apps"
copy_file "$SCRIPT_DIR/bin/moko" "$TARGET/bin/moko"
chmod +x "$TARGET/bin/moko"
copy_file "$SCRIPT_DIR/share/applications/moko.desktop" "$TARGET/share/applications/moko.desktop"
copy_file "$SCRIPT_DIR/share/icons/hicolor/256x256/apps/moko.png" \
  "$TARGET/share/icons/hicolor/256x256/apps/moko.png"

# Install user-local integration (launcher on PATH + desktop entry/icon).
LOCAL_BIN="$HOME/.local/bin"
LOCAL_APPS="$HOME/.local/share/applications"
LOCAL_ICONS="$HOME/.local/share/icons/hicolor/256x256/apps"
mkdir -p "$LOCAL_BIN" "$LOCAL_APPS" "$LOCAL_ICONS"
ln -sfn "$TARGET/bin/moko" "$LOCAL_BIN/moko"
cp -f "$TARGET/share/applications/moko.desktop" "$LOCAL_APPS/moko.desktop"
cp -f "$TARGET/share/icons/hicolor/256x256/apps/moko.png" "$LOCAL_ICONS/moko.png"
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$LOCAL_APPS" >/dev/null 2>&1 || true
fi

echo "==> Installed launcher: $LOCAL_BIN/moko -> $TARGET/bin/moko"
echo "==> Done: runtime assembled in $TARGET"
