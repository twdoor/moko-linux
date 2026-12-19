# shellcheck shell=bash
# Sourced by install.sh for interactive setup only.
screen=false
block='█'
reset='' bold='' accent='' muted='' danger=''
pink='' peach='' gold='' mint='' sky='' violet=''
if [[ -t 0 && -t 1 && ${TERM:-dumb} != dumb ]]; then
  screen=true
  if [[ -z ${NO_COLOR:-} ]]; then
    reset=$'\e[0m' bold=$'\e[1m' muted=$'\e[2m' accent=$'\e[1;36m' danger=$'\e[1;31m'
    pink=$'\e[38;5;211m' peach=$'\e[38;5;216m' gold=$'\e[38;5;222m'
    mint=$'\e[38;5;122m' sky=$'\e[38;5;117m' violet=$'\e[38;5;141m'
  fi
fi

close_menu() {
  if $screen; then printf '\033[?25h\033[?1049l'; fi
}

draw_logo() {
  local logo
  logo="${pad}   ${pink}▄████${peach}▄        ${mint}▄████${sky}▄${reset}
${pad}  ${pink}████${peach}████▄    ${mint}▄████${sky}████${reset}     ${bold}Moko for Linux${reset}
${pad}  ${peach}██████${gold}███▄  ${mint}▄████${sky}█████${reset}     ${muted}Unofficial setup${reset}
${pad}  ${peach}███${gold}███████${mint}██████${sky}██████${reset}
${pad}  ${gold}██████ ▀█${mint}█████▀ ${sky}████${violet}██${reset}     ${accent}${status}${reset}
${pad}  ${gold}███${mint}███   ▀██▀   ${sky}██${violet}████${reset}     ${muted}${location:0:cols-30}${reset}
${pad}  ${gold}█${mint}████▀          ${violet}█████▀${reset}
${pad}  ${mint}███▀            ${violet}███▀${reset}"
  if (( ${#block} != 1 )); then
    logo=${logo//█/#}
    logo=${logo//▄/_}
    logo=${logo//▀/\'}
  fi
  printf '%s\n\n' "$logo"
}

# Draw only as many choices as fit, keeping the cursor in view.
draw_menu() {
  local rows=24 width=80 cols pad rule offset=0 i start=0 end=$count
  local label note style cursor marker='›' dash='─'
  local keys='↑ ↓  Move    Enter  Select    Esc  Back    q  Quit'
  if $screen; then
    read -r rows width < <(stty size 2>/dev/null) || :
    (( width > 0 )) || width=80
    (( rows > 0 )) || rows=24
    offset=$((rows > 20 ? (rows - 20) / 2 : 0))
    printf '\033[H\033[J\033[%d;1H' "$((offset+1))"
  fi
  cols=$((width > 72 ? 72 : width))
  if (( ${#block} != 1 )); then
    marker='>' dash='-'
    keys='j/k  Move    Enter  Select    Esc  Back    q  Quit'
  fi
  if (( cols < 52 )); then keys='Enter select   Esc back   q quit'; fi
  printf -v pad '%*s' "$(( (width - cols) / 2 ))" ''
  printf -v rule '%*s' "$((cols - 1))" ''
  rule="${muted}${rule// /$dash}${reset}"
  if (( rows >= 20 && cols >= 60 )); then
    draw_logo
    rows=$((rows - offset - 9))
  else
    printf '%s%sMoko for Linux%s  %s\n' "$pad" "$bold" "$reset" "$status"
    rows=$((rows - 1))
  fi

  printf '%s%s%s%s\n%s%s\n' "$pad" "$bold" "${title:0:cols-1}" "$reset" "$pad" "$rule"
  local visible=$((rows > 6 ? rows - 6 : 1))
  if $screen && (( count > visible )); then
    (( selected >= visible )) && start=$((selected - visible + 1))
    end=$((start + visible))
  fi
  for ((i=start; i<end; i++)); do
    label=${options[2*i]} note=${options[2*i+1]}
    style='' cursor=' '
    if (( i == selected )); then
      style=$accent cursor=$marker
      [[ "$label" == 'Remove Moko' ]] && style=$danger
    fi
    printf '%s%s%s %d  ' "$pad" "$style" "$cursor" "$((i+1))"
    if (( cols >= 60 && ${#label} <= 21 )); then
      printf '%-21s%s %s%s%s\n' "$label" "$reset" "$muted" "${note:0:cols-29}" "$reset"
    else
      printf '%s%s\n' "${label:0:cols>7 ? cols-7 : 1}" "$reset"
    fi
  done
  printf '%s%s\n' "$pad" "$rule"
  if $screen; then
    printf '%s%s%s%s' "$pad" "$muted" "${keys:0:cols-1}" "$reset"
  else
    printf 'Number [default %d], b to go back or q to quit > ' "$((selected+1))"
  fi
}

# Each entry has a short label and a description. PICK is zero-based.
menu() {
  local title=$1 selected=$2 key seq resized=false
  shift 2
  local options=("$@") count=$(($# / 2))
  if $screen; then trap 'resized=true' WINCH; fi
  while true; do
    draw_menu
    if $screen; then
      # Bash dispatches resize traps between reads.
      until IFS= read -rsn1 -t 0.3 key; do
        (( $? > 128 )) || exit 0
        if $resized; then resized=false; draw_menu; fi
      done
      if [[ $key == $'\e' ]]; then
        if ! IFS= read -rsn2 -t 0.1 seq; then PICK=-1; break; fi
        case "$seq" in
          '[A'|OA) key=k ;;
          '[B'|OB) key=j ;;
          *) continue ;;
        esac
      fi
    else
      IFS= read -r key || exit 0
    fi
    case "$key" in
      k|K) selected=$(((selected+count-1) % count)) ;;
      j|J) selected=$(((selected+1) % count)) ;;
      '') PICK=$selected; break ;;
      q|Q) exit 0 ;;
      b|B) PICK=-1; break ;;
      *) if [[ $key =~ ^[1-9][0-9]{0,4}$ ]] && (( key <= count )); then
           selected=$((key-1))
           if ! $screen; then PICK=$selected; break; fi
         fi ;;
    esac
  done
  trap - WINCH
}

choose_file() {
  local downloads="$HOME/Downloads" configured file name answer
  local files=() choices=()
  if has xdg-user-dir; then
    configured="$(xdg-user-dir DOWNLOAD 2>/dev/null || true)"
    if [[ -d "$configured" && "$configured" != "$HOME" ]]; then
      downloads="$configured"
    fi
  fi
  for file in "$downloads"/[Mm][Oo][Kk][Oo]*.[Ee][Xx][Ee]; do
    [[ -f "$file" ]] || continue
    files+=("$file")
    name=${file##*/}
    choices+=("${name//[[:cntrl:]]/?}" "Downloads")
  done
  menu 'Choose a Windows x64 installer' 0 "${choices[@]}" 'Paste a path' 'Drag and drop also works' 'Back' ''
  if (( PICK < 0 || PICK > ${#files[@]} )); then return; fi
  if (( PICK < ${#files[@]} )); then
    EXE=${files[PICK]}
    return
  fi
  if $screen; then printf '\r\033[K\033[?25h'; fi
  printf 'Drop the .exe here or paste its path. Leave blank to go back.\n'
  while true; do
    IFS= read -er -p 'File > ' answer || exit 0
    if [[ -z $answer ]]; then
      if $screen; then printf '\033[?25l'; fi
      return
    fi
    # Leave missing package guidance to the preflight in install.sh.
    if ! has python3; then EXE=$answer; return; fi
    EXE="$(clean_path "$answer")"
    if [[ -f "$EXE" && "${EXE,,}" == *.exe ]]; then return; fi
    EXE=
    echo 'Choose an existing Windows .exe file.'
  done
}

choose_download() {
  local url latest=''
  if $screen; then printf '\r\033[K'; fi
  printf 'Checking cubebrush.co for the latest Windows x64 build…\n'
  # Never cache a signed redirect. Only use its filename for the version
  # check. A server that refuses HEAD may still allow the actual download.
  if has curl && url=$(curl -fsIL --proto '=https' --max-time 10 -A "$AGENT" \
      -w '%{url_effective}' -o /dev/null "$WINDOWS_URL"); then
    if [[ ${url%%\?*} =~ /Moko-([0-9]+\.[0-9]+\.[0-9]+)-windows-x64-setup\.exe$ ]]; then
      latest=${BASH_REMATCH[1]}
    fi
  fi
  if [[ -z $latest ]]; then
    menu 'Could not check the version on cubebrush.co' 0 \
         'Try download' 'Get the latest Windows x64 installer' \
         'Install from file' 'Choose a local .exe' 'Back' ''
    case $PICK in
      0) ACTION=download ;;
      1) choose_file ;;
    esac
  elif [[ $latest == "$current" ]]; then
    menu "Moko $current is up to date" 0 'Back' '' 'Reinstall' 'Refresh the Linux fixes and launcher'
    if (( PICK == 1 )); then ACTION=download; fi
  else
    menu "Moko $latest  ·  cubebrush.co" 0 \
         'Download and install' 'Extract the .exe without running it' 'Back' ''
    if (( PICK == 0 )); then ACTION=download; fi
  fi
}

choose_action() {
  local status='Not installed' location=${TARGET/#"$HOME"/\~} current='' PICK home=0
  location=${location//[[:cntrl:]]/?}
  local choices=('Install Moko' 'Download from Cubebrush' 'Install from file' 'Choose a local .exe')
  local actions=(download file quit)
  if is_installed; then
    current="$(moko_version "$RUNTIME/resources/app.asar")"
    status="Installed${current:+  ·  $current}"
    choices=('Update Moko' 'Check Cubebrush for updates' 'Install from file' 'Choose a local .exe'
             'Remove Moko' 'Keep drawings and settings')
    actions=(download file remove quit)
  fi
  trap close_menu EXIT
  if $screen; then printf '\033[?1049h\033[?25l'; fi
  while [[ -z $ACTION && -z $EXE ]]; do
    menu 'Manage Moko' "$home" "${choices[@]}" 'Quit' ''
    (( PICK >= 0 )) || exit 0
    home=$PICK
    case ${actions[PICK]} in
      download) choose_download ;;
      file) choose_file ;;
      remove)
        menu 'Remove Moko? Drawings and settings stay.' 0 'Cancel' '' 'Remove Moko' 'Delete the app and shortcuts'
        if (( PICK == 1 )); then ACTION=remove; fi ;;
      quit) exit 0 ;;
    esac
  done
  close_menu
  trap - EXIT
}

# Read package.json directly from the ASAR header and payload. This works
# for older installs too, without starting Moko or fetching tools from npm.
moko_version() {
  has python3 || return 0
  python3 - "$1" <<'PY'
import json, re, struct, sys

try:
    with open(sys.argv[1], 'rb') as archive:
        _, header_size, _, length = struct.unpack('<4I', archive.read(16))
        if length > 16 * 1024 * 1024:
            sys.exit()
        package = json.loads(archive.read(length))['files']['package.json']
        archive.seek(8 + header_size + int(package['offset']))
        size = int(package['size'])
        if not 0 < size <= 65536:
            sys.exit()
        version = json.loads(archive.read(size))['version']
        if re.fullmatch(r'\d+\.\d+\.\d+(?:-[a-zA-Z0-9.-]+)?', version):
            print(version)
except (OSError, KeyError, ValueError, TypeError, struct.error, OverflowError):
    pass
PY
}
