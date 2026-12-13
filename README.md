# NTFS Magic

A lightweight, native macOS desktop app (inspired by [NTFSTool](https://github.com/ntfstool/ntfstool)) for safe, one-click read/write access to Windows (NTFS) drives on modern macOS (Apple Silicon & Intel) — with **no kernel extensions**, **no Reduced Security mode**, and **no paid Apple Developer FSKit provisioning profile** required.

## Features

- **Live drive detection** via Apple's `DiskArbitration` framework (zero background polling)
- **Kext-less Read & Write on macOS 15.4+ / 26** using a bundled FSKit-patched `ntfs-3g` + fd-passing helper over `macFUSE 5`'s FSKit backend (`-o backend=fskit`), with Settings support for `macFUSE VFS` and `FUSE-T`
- **Finder-compatible extended attributes** (`streams_interface=openxattr`) and optional `windows_names` / `noappledouble` safety flags
- **Safe by default:** refuses to force-mount dirty/hibernated NTFS volumes automatically, restores macOS's read-only mount if a read-write mount fails, and offers an explicit **Clear Dirty State & Mount RW** recovery path (`ntfsfix -d`) when needed
- **Native macOS UX:** adaptive Light/Dark single window, optional menu bar extra, capacity bars, Finder reveal, safe eject, and raw-output activity log

## How FSKit Mounting Works

On macOS 15.4+ / 26, `macFUSE 5`'s FSKit extensions are registered per console user, so `ntfs-3g` must run as the logged-in user rather than `root`, while opening raw external block devices (`/dev/disk*`) requires `root` + Full Disk Access:

1. `NTFSMagic.app` prompts for your administrator password and invokes `sudo` directly as a child process (preserving the app's TCC Full Disk Access attribution).
2. `ntfs-magic-fdmount` (`Sources/FDMountHelper/ntfs-magic-fdmount.c`) validates the device path, unmounts macOS's read-only volume, opens `/dev/diskXsY` read-write as **fd 3**, creates the mount point under `/Volumes/`, drops all root privileges (`initgroups` / `setgid` / `setuid`), and `execv`s the bundled patched `ntfs-3g-fskit` on `/dev/fd/3`.
3. `vendor/ntfs-3g-fskit.patch` applies two small macOS-only changes to upstream `ntfs-3g 2026.9.28` (skipping the Linux-only unprivileged `fuseblk` refusal and calling `dup(N)` for `/dev/fd/N`).

## Requirements

- **macOS 15.4+** (tested on macOS 26.4 Apple Silicon)
- **`macFUSE 5`** (`brew install --cask macfuse`) with its File System Extensions enabled in **System Settings → General → Login Items & Extensions → File System Extensions**
- **Build tools** (only needed to compile the bundled `ntfs-3g-fskit` on first build):

```bash
brew install autoconf automake libtool pkgconf libgcrypt gettext
```

- *(Optional, for dirty-volume recovery via `ntfsfix` or VFS fallback):*

```bash
brew tap gromgit/homebrew-fuse
brew trust --formula gromgit/fuse/ntfs-3g-mac
brew install gromgit/fuse/ntfs-3g-mac
```

## Build & Run

```bash
# Builds patched ntfs-3g-fskit (cached in Resources/bin/), compiles NTFSMagic + fdmount helper,
# assembles & signs dist/NTFSMagic.app, and launches it
./script/build_and_run.sh

# Run unit tests
swift test -Xswiftc -warnings-as-errors
```

Optional script flags: `./script/build_and_run.sh --verify`, `--logs`, `--debug`.

### One-Time macOS Permission Setup
Grant **Full Disk Access** to `dist/NTFSMagic.app` in **System Settings → Privacy & Security → Full Disk Access**, then quit and reopen **NTFS Magic** (the app's setup banner includes one-click buttons to open Full Disk Access settings and reveal the app bundle in Finder).

## Troubleshooting

- **macFUSE "Unexpected Error" right after enabling extensions on macOS 26:** macOS's `fskit_agent` / `extensionkitservice` can cache a stale extension UUID. Restart them (no reboot required) and retry:
  ```bash
  killall -9 fskit_agent extensionkitservice
  ```
