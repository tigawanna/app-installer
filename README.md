# App Installer

One small program that installs, updates and removes the tigawanna desktop apps. It is written in V
with [V UI](https://github.com/vlang/ui): no webview, no GTK, about 3.4 MB on Linux.

## Download

| System | File |
| --- | --- |
| Windows | [app-installer-windows-amd64.exe](https://github.com/tigawanna/app-installer/releases/latest/download/app-installer-windows-amd64.exe) |
| macOS (Intel and Apple silicon) | [app-installer-darwin-universal.zip](https://github.com/tigawanna/app-installer/releases/latest/download/app-installer-darwin-universal.zip) |
| Linux (x86-64) | [app-installer-linux-amd64](https://github.com/tigawanna/app-installer/releases/latest/download/app-installer-linux-amd64) |

### Open it the first time

The files are not signed with a paid Windows or Apple certificate, so both systems ask first.

- **Windows:** if SmartScreen appears, choose **More info**, then **Run anyway**.
- **macOS:** unzip it and open it once. When macOS blocks it, go to **System Settings → Privacy &
  Security** and choose **Open Anyway**.
- **Linux:** make it executable, then run it:

  ```bash
  chmod +x ~/Downloads/app-installer-linux-amd64 && ~/Downloads/app-installer-linux-amd64
  ```

## Use

Run it to open the window, or use it from a terminal:

```bash
app-installer list
app-installer install tangerine
app-installer update              # everything that has a newer release
app-installer uninstall tangerine
```

## Build

V UI changes daily and needs a recent V. `.github/workflows/build-one.yml` pins the commits of both that
are known to work together.

```bash
v install ui
```

```bash
VERSION=0.1.0 bash scripts/build.sh
```

That makes the small release build in `dist/` and takes a minute or more. While working on it, this takes
seconds:

```bash
v -d ui_custom_rendering -o bin/app-installer .
```

`-d ui_custom_rendering` makes Windows and macOS draw the same window as Linux instead of using native
controls. Tests: `v test core`

## Release

Push a tag such as `v0.1.0`. The workflow builds each system and installs and removes a real app on it.
Linux and Windows are published with `SHA256SUMS` as soon as both pass; macOS attaches to the same release
when it is done. If macOS fails or GitHub has no Mac free, the release stays up without it: use **Re-run
failed jobs** to add it later. Until then the release offers the previous macOS download.

Every push to `main` builds and tests without publishing; the files and a picture of each window are on the
run's page.

The Windows build is a window program, so its terminal commands work but print nothing.

## Add an app

Add an entry to `catalog.json`, and a 96×96 icon to `icons/` listed in `write_icons` (`window.v`).
Each release needs:

- one file per platform, named as in the catalog: a bare binary for Linux and Windows, a zipped
  `.app` for macOS
- a `SHA256SUMS` file
- a `<file>.sig` next to each file, if the catalog has a `public_key` for the app

## How it decides things

- **Which release:** the newest one that has a file for this platform, skipping pre-releases. It reads
  GitHub's release feed, not the API, which allows only 60 requests an hour per network.
- **Which version is installed:** by the file's hash, compared with each release's `SHA256SUMS`. So it
  recognises copies from `install.sh` and apps that updated themselves. A hash it does not know is
  shown as a local build and only replaced after asking.
- **What it trusts:** the checksum always, and the Ed25519 signature for apps with a `public_key`.
  Nothing on disk changes until both pass.
- **What uninstall deletes:** the app, its launcher and its icon. Documents and settings stay.

## Updating itself

`app-installer self-update` fetches the newest release of this repository. That needs the repository to be
public. Set `self.public_key` in `catalog.json`, and sign the files when releasing, to require signatures.
