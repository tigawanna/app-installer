#!/usr/bin/env bash
# Opens the window and saves a picture of it, to see each system without owning it.
# A crashed window can leave the program running behind an error box, so on Linux and
# Windows it also looks for the blue (#2458d3) of the Install buttons in the picture.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p screenshot
case "$(uname -s)" in
  Linux)
    xvfb-run -a -s '-screen 0 760x440x24' bash -c \
      'bin/app-installer & sleep 12; kill -0 $!; import -window root screenshot/linux.png; kill $!'
    convert screenshot/linux.png -format %c histogram:info:- | grep -i '#2458D3'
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
      $i.Save("$PWD\screenshot\windows.png")
      $blue = 0
      for ($x = 0; $x -lt $b.Width; $x += 4) { for ($y = 0; $y -lt $b.Height; $y += 4) {
        if (($i.GetPixel($x, $y).ToArgb() -band 0xffffff) -eq 0x2458d3) { $blue++ }
      } }
      "$blue button pixels found"
      if ($blue -lt 50) { exit 1 }'
    kill $!
    ;;
esac
