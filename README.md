# NTFS Magic

A lightweight, native macOS desktop app (inspired by [NTFSTool](https://github.com/ntfstool/ntfstool)) for safe, one-click read/write access to Windows (NTFS) drives — with no kernel extensions or paid Apple Developer FSKit provisioning required.

## Features

- **Live drive detection** via Apple's `DiskArbitration` framework (zero background polling)
- **One-click Mount Read-Write** using `ntfs-3g` over kext-less `macFUSE 5` FSKit (`-o backend=fskit`), with Settings support for `macFUSE VFS` and `FUSE-T`
- **Safe by default:** refuses to force-mount Windows hibernated / Fast Startup dirty NTFS volumes so your data stays intact
- **Native macOS experience:** single window + optional menu bar extra, adaptive Light/Dark mode, capacity progress bars, Finder reveal, safe eject, and operation log

## Requirements

- macOS 15+ (Apple Silicon / Intel)
- `macFUSE 5` (FSKit backend) or `FUSE-T`
- `ntfs-3g` installed via Homebrew:

```bash
brew tap gromgit/homebrew-fuse
brew trust --formula gromgit/fuse/ntfs-3g-mac
brew install gromgit/fuse/ntfs-3g-mac
```

## Build & Run

```bash
# Build dist/NTFSMagic.app and launch it
./script/build_and_run.sh

# Run unit tests
swift test
```

Optional script modes: `./script/build_and_run.sh --verify`, `--logs`, `--debug`.
