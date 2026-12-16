# Shared by setup and the launcher. Listing names includes services that can
# start on demand and doesn't open a wallet or prompt the user.
moko_password_store() {
  local services name rest wallet=
  if ! services="$(busctl --user --no-pager --no-legend --full list 2>/dev/null)"; then
    # Without a session bus listing, let Electron detect Plasma's wallet.
    case ":${XDG_CURRENT_DESKTOP:-}:" in
      *:KDE:*) return 0 ;;
      *) echo gnome-libsecret; return 0 ;;
    esac
  fi

  # Preserve the previous store when possible. oo7 and GNOME Keyring both
  # implement Secret Service. KWallet 6 can also advertise its v5 alias.
  while read -r name rest; do
    case "$name" in
      org.freedesktop.secrets) echo gnome-libsecret; return 0 ;;
      org.kde.kwalletd6) wallet=kwallet6 ;;
      org.kde.kwalletd5) wallet=${wallet:-kwallet5} ;;
    esac
  done <<< "$services"
  if [[ -z "$wallet" ]]; then
    echo "Moko: No Secret Service or KWallet detected. Sign-in may fail." >&2
    echo "See https://github.com/twdoor/moko-linux#sign-in" >&2
    # Moko rejects basic_text on unrecognized desktops. Try Secret Service
    # in case a provider starts later in the session.
    wallet=gnome-libsecret
  fi
  echo "$wallet"
}
