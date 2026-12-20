<p align="center">
  <img src="docs/assets/banner.png" alt="NTFS Magic — Native macOS NTFS Read & Write App Preview" width="100%" />
</p>

# NTFS Magic

**Your drive. Your files.** A lightweight, native macOS desktop app (inspired by [NTFSTool](https://github.com/ntfstool/ntfstool)) for safe, one-click read/write access to Windows (NTFS) drives on modern macOS (Apple Silicon & Intel) — with **no kernel extensions**, **no Reduced Security mode**, and **no paid Apple Developer FSKit provisioning profile** required.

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

### Local Machine Configuration (`signing.local.env`)
To keep personal bundle identifiers and code-signing identities out of git while preserving macOS **Full Disk Access (TCC)** across rebuilds (including when running builds via local coding agents):

```bash
cp signing.local.env.example signing.local.env
```

Edit `signing.local.env` with your local `BUNDLE_ID` and `SIGN_IDENTITY` (from `security find-identity -v -p codesigning`). `signing.local.env` is gitignored and automatically sourced by `./script/build_and_run.sh`. Without it, the script defaults to `BUNDLE_ID="io.ntfsmagic.app"` and auto-detects an `Apple Development` certificate or falls back to ad-hoc signing.

### One-Time macOS Permission Setup
Grant **Full Disk Access** to `dist/NTFSMagic.app` in **System Settings → Privacy & Security → Full Disk Access**, then quit and reopen **NTFS Magic** (the app's setup banner includes one-click buttons to open Full Disk Access settings and reveal the app bundle in Finder).

## Troubleshooting

- **macFUSE "Unexpected Error" right after enabling extensions on macOS 26:** macOS's `fskit_agent` / `extensionkitservice` can cache a stale extension UUID. Restart them (no reboot required) and retry:
  ```bash
  killall -9 fskit_agent extensionkitservice
  ```

## Packaging as an Installable DMG

Building from source works locally without a paid Apple Developer account. To ship **NTFS Magic** as a drag-and-drop `.dmg` that opens cleanly on other Macs without Gatekeeper warnings, you will need:

1. **Developer ID Application certificate (paid Apple Developer Program):**
   - Set `SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"` in `signing.local.env`.
   - `script/build_and_run.sh` automatically enables hardened runtime (`--options runtime --timestamp`) for `Developer ID Application` identities when signing `NTFSMagic`, `ntfs-magic-fdmount`, and `ntfs-3g-fskit`.
2. **Self-contained dynamic libraries for `ntfs-3g-fskit`:**
   - The local dev build links `ntfs-3g-fskit` against Homebrew's `libintl.8.dylib` (`gettext`) and `/usr/local/lib/libfuse.2.dylib` (`macFUSE 5`).
   - For a portable `.dmg`, bundle `libintl.8.dylib` into `Contents/Frameworks/` and rewrite its load path with `install_name_tool` (or build `ntfs-3g` with `--disable-nls`), and build a universal (`arm64` + `x86_64`) binary if targeting Intel Macs as well.
3. **Create, sign, and notarize the `.dmg`:**
   - Package `dist/NTFSMagic.app` plus an `/Applications` symlink using `create-dmg` or `hdiutil create`.
   - Notarize with `xcrun notarytool submit NTFSMagic.dmg --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" --wait` and staple with `xcrun stapler staple NTFSMagic.dmg`.
4. **End-user runtime requirements:**
   - Users still need **macFUSE 5** installed (with its File System Extensions enabled in *System Settings → Login Items & Extensions*) and must grant **Full Disk Access** to `NTFSMagic.app` once after dragging it to `/Applications`.

## Maintenance & Contributions

This software is provided **as-is**, without warranty of any kind. It was built for personal use, and periodic updates are driven primarily by personal need rather than community roadmaps. Feature requests may or may not be adopted depending on available time, effort, and maintainer opinions.

That said, if you run into a bug or want to adapt it to your own workflow, you are very welcome to **fork the repository** or **open a pull request** with fixes.

## Credits & License

- App source is licensed under the MIT License (see [LICENSE](LICENSE)).
- Uses upstream [`tuxera/ntfs-3g`](https://github.com/tuxera/ntfs-3g) (GPL-2.0-or-later) compiled locally by `vendor/build-ntfs-3g.sh`.
- The macOS FSKit unprivileged `/dev/fd` mounting patch (`vendor/ntfs-3g-fskit.patch`) is inspired by [`zgbl/OpenNTFS`](https://github.com/zgbl/OpenNTFS).
