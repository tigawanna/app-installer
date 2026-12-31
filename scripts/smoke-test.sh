#!/usr/bin/env bash
# Installs a real, signed app from GitHub, checks it, and removes it again. It
# changes the current user's folders, so it is meant for CI machines.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${CI:-}" != true ]; then echo "This installs and removes apps; run it in CI only." >&2; exit 1; fi

app=tangerine
installer=bin/app-installer
state() { "$installer" list | tr -d '\r' | awk -v app="$app" '$1 == app { print $2 }'; }
expect() {
  local actual
  actual=$(state)
  if [ "$actual" != "$1" ]; then echo "expected $app to be $1, found $actual" >&2; exit 1; fi
  echo "ok: $app is $1"
}

"$installer" version
expect not_installed
"$installer" install "$app" | tr '\r' '\n' | tail -2
expect up_to_date
case "$(uname -s)" in
  Linux) test -x ~/.local/bin/tangerine && test -f ~/.local/share/applications/com.tigawanna.tangerine.desktop ;;
  Darwin) test -d ~/Applications/Tangerine.app && codesign --verify ~/Applications/Tangerine.app ;;
  *) test -f "$LOCALAPPDATA/Tangerine/tangerine.exe" && test -f "$APPDATA/Microsoft/Windows/Start Menu/Programs/Tangerine.lnk" ;;
esac
echo "ok: files are in place"
"$installer" uninstall "$app"
expect not_installed
case "$(uname -s)" in
  Linux) test ! -e ~/.local/share/applications/com.tigawanna.tangerine.desktop ;;
  Darwin) test ! -e ~/Applications/Tangerine.app ;;
  *) test ! -e "$APPDATA/Microsoft/Windows/Start Menu/Programs/Tangerine.lnk" ;;
esac
echo "ok: nothing is left behind"
