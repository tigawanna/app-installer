#!/usr/bin/env bash
# Opens the window and saves a picture of it, to see each system without owning it.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p screenshot
case "$(uname -s)" in
  Linux)
    xvfb-run -a -s '-screen 0 760x440x24' bash -c \
      'bin/app-installer & sleep 12; kill -0 $!; import -window root screenshot/linux.png; kill $!'
    ;;
  Darwin)
    open "bin/App Installer.app"
    sleep 12
    pgrep -x app-installer
    screencapture -x screenshot/macos.png
    pkill -x app-installer
    ;;
  *)
    dist/app-installer-windows-amd64.exe &
    sleep 12
    kill -0 $!
    powershell -NoProfile -Command '
      Add-Type -AssemblyName System.Windows.Forms, System.Drawing
      $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
      $i = New-Object System.Drawing.Bitmap $b.Width, $b.Height
      [System.Drawing.Graphics]::FromImage($i).CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
      $i.Save("$PWD\screenshot\windows.png")'
    kill $!
    ;;
esac
