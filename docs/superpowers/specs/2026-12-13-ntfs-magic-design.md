# NTFS Magic — Design Specification

Date: 2026-12-13
Repository: `ntfs-magic`
Target Platform: macOS 15+ (tested on macOS 26.4 `arm64`, Apple Silicon)
Toolchain: Swift 6 / SwiftPM (Xcode 26.6)

---

## 1. Purpose & Scope

**NTFS Magic** is a lightweight, native macOS desktop utility inspired by [NTFSTool](https://github.com/ntfstool/ntfstool) that gives users simple, safe, one-click read/write access to NTFS external drives without requiring a paid Apple Developer FSKit provisioning profile or kernel extension (Reduced Security).

### Core Goals
- Live detection of connected NTFS volumes (mounted read-only, mounted read-write, or unmounted) with zero background polling.
- One-click **Mount Read-Write** using open-source `ntfs-3g` over a kext-less FUSE layer (defaulting to `macFUSE 5` FSKit backend `-o backend=fskit`, with configurable fallbacks for `macFUSE VFS` and `FUSE-T`).
- **Safe by default:** never force-mount or delete Windows hibernation files (`remove_hiberfile`) automatically; classify dirty/hibernated volumes and explain how to resolve safely.
- Native macOS UX: clean single window + optional compact menu bar extra, adaptive Light/Dark mode, Finder reveal, safe eject, and guided setup diagnostics when `ntfs-3g` or macFUSE FSKit is missing/disabled.

### Non-Goals (YAGNI)
- Custom Apple FSKit driver (`com.apple.developer.fskit.fsmodule` requires paid Apple Developer Program provisioning).
- Disk formatting, partitioning, NTFS repair (`ntfsfix`), or S.M.A.R.T. monitoring.
- Background `LaunchDaemon` auto-remounting on plug-in (can be added later without changing the core).
- Localization beyond English, telemetry, or network access.

---

## 2. Architecture & Package Layout

The repository is a SwiftPM package with a pure, UI-independent core library (`NTFSMagicCore`) and a native SwiftUI + AppKit desktop app (`NTFSMagic`).

```text
ntfs-magic/
├── Package.swift
├── Sources/
│   ├── NTFSMagicCore/
│   │   ├── Models/
│   │   │   ├── NTFSVolume.swift          # Immutable volume snapshot model
│   │   │   ├── MountState.swift          # readWrite | readOnly | unmounted
│   │   │   ├── FUSEBackend.swift         # macFUSEFSKit | macFUSEVFS | fuseT
│   │   │   ├── MountOptions.swift        # windowsNames, noAppleDouble, backend, custom binary
│   │   │   ├── DependencyStatus.swift    # ntfs-3g path, macFUSE / FUSE-T presence, FSKit status
│   │   │   └── MountError.swift          # Classified errors with user-facing recovery guidance
│   │   ├── Parsing/
│   │   │   ├── DiskutilPlistParser.swift # Parses `diskutil list -plist` & `diskutil info -plist`
│   │   │   ├── MountTableParser.swift    # Parses active mount entries (device, path, fsType, flags)
│   │   │   └── NTFS3GErrorClassifier.swift # Maps stderr/exit codes to MountError cases
│   │   ├── Commands/
│   │   │   └── MountCommandBuilder.swift # Deterministic shell/argv builders & shell escaping
│   │   ├── Protocols/
│   │   │   ├── DiskDiscovering.swift
│   │   │   ├── MountControlling.swift
│   │   │   └── EnvironmentChecking.swift
│   │   └── Stores/
│   │       └── VolumeStore.swift         # @Observable @MainActor root state, action orchestration, log ring
│   └── NTFSMagic/
│       ├── App/
│       │   ├── NTFSMagicApp.swift        # @main, WindowGroup("main"), MenuBarExtra, Settings
│       │   └── AppDelegate.swift         # Regular Dock activation policy + foreground activation
│       ├── Services/
│       │   ├── DiskArbitrationMonitor.swift # DASession callbacks for disk changes
│       │   ├── SystemDiskDiscovery.swift    # diskutil plist + getfsstat live volume snapshot
│       │   ├── SystemMountController.swift  # Elevated ntfs-3g remount, RO mount, unmount, eject
│       │   ├── SystemEnvironmentChecker.swift # Finds ntfs-3g, macFUSE, FUSE-T, FSKit modules
│       │   └── ProcessRunner.swift          # Clean async Foundation.Process wrapper
│       ├── Views/
│       │   ├── ContentView.swift         # Main window layout, toolbar, empty state, error banner
│       │   ├── VolumeCardView.swift      # Status pill, capacity bar, details, action buttons
│       │   ├── SetupBannerView.swift     # Actionable banner for missing ntfs-3g or FSKit setup
│       │   ├── MenuBarContentView.swift  # Compact <=30-char menu items for MenuBarExtra
│       │   ├── LogSheetView.swift        # Lightweight viewer for recent mount/unmount output
│       │   └── SettingsView.swift        # Backend picker, mount flags, binary override, menu bar
│       └── Support/
│           └── ByteCountFormatting.swift # Consistent capacity & mount-path display helpers
├── Tests/
│   └── NTFSMagicCoreTests/
│       ├── DiskutilPlistParserTests.swift
│       ├── MountTableParserTests.swift
│       ├── MountCommandBuilderTests.swift
│       ├── NTFS3GErrorClassifierTests.swift
│       └── VolumeStoreLogicTests.swift
├── Resources/
│   └── Info.plist                        # Bundle metadata used when packaging .app
├── script/
│   └── build_and_run.sh                  # Builds SwiftPM binary, assembles .app bundle, launches
├── .codex/
│   └── environments/
│       └── environment.toml              # Run button bootstrap pointing to script/build_and_run.sh
└── docs/
    └── superpowers/specs/
        └── 2026-12-13-ntfs-magic-design.md
```

### Unit Boundaries
- **`NTFSMagicCore`** has zero imports of `AppKit`, `SwiftUI`, or `DiskArbitration`. Every parser, classifier, and command builder is a pure function on value types, making it deterministic and trivially testable via `swift test`.
- **`VolumeStore`** depends only on `DiskDiscovering`, `MountControlling`, and `EnvironmentChecking` protocols, allowing full unit tests of state transitions (`busy` flags, error display, silent auth cancellation, post-action refresh) without touching real disks.
- **`Services/*`** contain all OS integration (`DiskArbitration`, `getfsstat`, `Process`, `osascript` privilege escalation, `NSWorkspace`).

---

## 3. Data Flow

### 3.1 Live Volume Discovery
1. On launch, `DiskArbitrationMonitor` creates a `DASession` scheduled on a serial dispatch queue and registers callbacks for:
   - `DARegisterDiskAppearedCallback`
   - `DARegisterDiskDisappearedCallback`
   - `DARegisterDiskDescriptionChangedCallback`
2. Events are debounced (250 ms) to coalesce multi-step mount/unmount transitions into a single refresh.
3. `SystemDiskDiscovery.discoverVolumes()` runs:
   - `diskutil list -plist` to enumerate physical/external partitions.
   - Filters candidate partitions (excluding internal APFS/EFI/recovery partitions) and inspects them via `diskutil info -plist <bsdName>`.
   - Selects partitions where `FilesystemType == "ntfs"` or `FilesystemName` contains `"NTFS"` (or `Content == "Microsoft Basic Data"` when mounted as `ntfs` / `macfuse` / `fuse-t` / `ntfs-3g`).
   - Queries active mounts via POSIX `getfsstat` to determine authoritative read-only (`MNT_RDONLY`) vs read-write state and active filesystem type (`ntfs`, `macfuse`, `fuse-t`, `nfs`). Matching checks `f_mntfromname == deviceNode` first, then falls back to `f_mntonname == diskutilMountPoint` (or matching volume name under `/Volumes/`) so FUSE/NFSv4 mounts with synthetic source strings are still matched accurately.
4. Produces an array of `NTFSVolume` sorted by volume name, then BSD identifier (`disk13s2`).

### 3.2 Mount Read-Write Flow
When the user clicks **Mount Read-Write** on a volume (e.g., `/dev/disk13s2`, `"Seagate Backup Plus Drive"`):
1. `VolumeStore` checks `DependencyStatus` first. If `ntfs-3g` is missing, surfaces `MountError.ntfs3gNotInstalled` immediately without prompting for a password.
2. Marks that volume's BSD identifier as busy (`activeOperations.insert(volume.bsdName)`).
3. `MountCommandBuilder` generates a single atomic elevated shell script:
   - Step A: If currently mounted, run `/usr/sbin/diskutil unmount <deviceNode>`. If that fails because of a root-owned FUSE mount, fall back to `/sbin/umount <currentMountPoint>`. Abort cleanly if the volume is busy.
   - Step B: Choose a clean mount point `/Volumes/<SanitizedVolumeName>` (reusing the original name when available, or appending ` 1`, ` 2`, etc. if an unrelated non-empty directory occupies that path) and create it with `/bin/mkdir -p`.
   - Step C: Run `<ntfs3gPath> <deviceNode> <mountPoint> -o <options>`:
     - **macFUSE FSKit (default):** `backend=fskit,volname=<Name>,uid=<uid>,gid=<gid>,auto_xattr` + optional `noappledouble` (default on) + optional `windows_names` (default on). Note: intentionally omits `local` unless opted in, avoiding the macOS 26 `macfuse-local` registration issue while still mounting cleanly in `/Volumes/`.
     - **macFUSE VFS:** `volname=<Name>,uid=<uid>,gid=<gid>,local,auto_xattr` + optional flags.
     - **FUSE-T (NFSv4):** `volname=<Name>,uid=<uid>,gid=<gid>,auto_xattr` + optional flags.
   - Step D: If `ntfs-3g` exits non-zero, remove the empty directory created in Step B and return stderr + exit code.
4. `SystemMountController` runs the script via macOS's native administrator authorization prompt (`osascript -e 'do shell script ... with administrator privileges'`), so the user authenticates at most once per mount action.
5. On completion, `VolumeStore` records the command summary and output in the in-memory log ring, triggers an immediate volume refresh, and clears the busy indicator.

### 3.3 Mount Read-Only, Eject, and Reveal
- **Mount Read-Only:** If mounted via FUSE RW, unmounts (elevated if root-owned) and runs `diskutil mount <deviceNode>` so macOS's built-in read-only NTFS driver remounts it.
- **Show in Finder:** Calls `NSWorkspace.shared.open(URL(fileURLWithPath: mountPoint))`.
- **Eject:** Runs `diskutil eject <wholeDiskIdentifier>` (e.g. `disk13`). If unmount fails due to root-owned FUSE mount, runs elevated `umount <mountPoint>` followed by `diskutil eject <wholeDiskIdentifier>`.

---

## 4. Error Handling & Safety

`NTFS3GErrorClassifier` maps stderr/exit codes into explicit `MountError` cases:

| Case | Detection Signal | User-Facing Behavior |
| --- | --- | --- |
| `userCancelled` | `osascript` error `-128` ("User canceled") | Silent reset — no error banner or alert. |
| `ntfs3gNotInstalled` | No `ntfs-3g` binary found in PATH / `/opt/homebrew/bin` / `/usr/local/bin` / custom override | Setup banner with exact Homebrew install command + Copy button. |
| `fuseBackendUnavailable` | Missing `/Library/Filesystems/macfuse.fs` (for macFUSE) or `libfuse-t.dylib` (for FUSE-T) | Actionable message naming the missing backend and pointing to Settings to switch backend. |
| `fskitExtensionDisabled` | stderr mentions FSKit extension not enabled / not registered / `mount_macfuse` FSKit failure | Inline guidance + button opening **System Settings → General → Login Items & Extensions**. |
| `windowsHibernatedOrDirty` | stderr contains `"Windows is hibernated"`, `"Metadata kept in Windows cache"`, or `"unclean file system"` | Safe refusal message explaining how to shut down Windows fully (disable Fast Startup) + one-click **Mount Read-Only** recovery action. |
| `volumeBusy` | stderr contains `"Resource busy"` or `"failed to unmount"` | Clear message advising to close open Finder windows/files using the drive + Retry button. |
| `commandFailed(exitCode, detail)` | Any other non-zero exit | Shows concise error summary with a **View Log** button showing full stderr. |

### Shell & Input Safety
- All arguments embedded in shell commands pass through strict single-quote POSIX shell escaping (`'...'` with `'` escaped as `'\''`).
- Device identifiers are validated against `^/dev/disk[0-9]+(s[0-9]+)*$` before passing to any privileged command.
- Volume names used for `/Volumes/<name>` are sanitized to strip `/` and `:` and disallow `.` / `..` path traversal.

---

## 5. User Interface Design

### Scenes (`NTFSMagicApp`)
1. **Main Window — `WindowGroup("NTFS Magic", id: "main")`:**
   - Default size `560 × 500`, minimum `480 × 380`, system-adaptive Light/Dark materials.
   - Native toolbar: Refresh (`⌘R`), Log (`⌘L`), Settings (`⌘,`).
   - Top **SetupBannerView** (visible only when `ntfs-3g` is missing or the chosen backend is unavailable).
   - Dismissible inline error banner with recovery actions when a mount/eject fails.
   - Scrollable list of **VolumeCardView** rows:
     - Drive icon (`externaldrive.fill` / `externaldrive.badge.checkmark`), volume title, and semantic status pill (**Read & Write** green, **Read-Only** amber, **Not Mounted** secondary).
     - Native `ProgressView` capacity bar with tabular-figure labels (`1.1 TB used of 4.0 TB • 2.9 TB free`).
     - Secondary metadata line (`disk13s2 • USB • /Volumes/Seagate Backup Plus Drive`).
     - Primary button (**Mount Read-Write** when RO/unmounted; **Show in Finder** when RW), secondary **Eject** button, and compact `•••` menu (**Mount Read-Only**, **Copy Mount Path**, **Copy Device Node**).
   - Native `ContentUnavailableView` empty state when no NTFS volumes are connected.
2. **Menu Bar Extra — `MenuBarExtra("NTFS Magic", systemImage: "externaldrive.fill")`:**
   - Controlled by `@AppStorage("showMenuBarExtra")` (default `true`).
   - Short scannable labels (`≤ 30` chars): truncated volume name + status indicator (`RW` / `RO`), submenu or direct actions (**Mount Read-Write**, **Show in Finder**, **Eject**), separator, **Open NTFS Magic**, **Refresh**, **Quit**.
3. **Settings — `Settings` scene:**
   - **FUSE Backend:** Picker (`macFUSE (FSKit — No Kext)`, `macFUSE (VFS / Kext)`, `FUSE-T (NFSv4)`) with detected availability badges.
   - **Mount Options:** `Enforce Windows-safe filenames (windows_names)` (default ON), `Prevent AppleDouble ._ files (noappledouble)` (default ON).
   - **Advanced:** Custom `ntfs-3g` binary path override (blank = auto-detect) + detected path readout.
   - **Interface:** Toggle `Show in menu bar`.

---

## 6. Build, Packaging & Testing

### Packaging (`script/build_and_run.sh`)
- Runs `swift build` for `NTFSMagic`.
- Assembles `build/NTFS Magic.app/Contents/{MacOS/NTFSMagic,Info.plist}`.
- Signs with available local `Apple Development` identity (falling back to ad-hoc `-` signing) so macOS recognizes the app bundle consistently.
- Terminates any stale `NTFSMagic` instance and launches `build/NTFS Magic.app`.

### Automated Tests (`swift test`)
- `DiskutilPlistParserTests`: parses real `diskutil list -plist` and `diskutil info -plist` fixtures (including `Seagate Backup Plus Drive` NTFS metadata, APFS exclusion, unmounted NTFS volumes).
- `MountTableParserTests`: verifies `MNT_RDONLY` vs writable detection across `ntfs`, `macfuse`, and `fuse-t` mounts.
- `MountCommandBuilderTests`: verifies exact option strings per backend, shell escaping with spaces/quotes in volume names, device identifier validation, and mount-point sanitization.
- `NTFS3GErrorClassifierTests`: verifies all error categories (hibernation/Fast Startup, FSKit disabled, busy volume, user cancelled `-128`, generic failure).
- `VolumeStoreLogicTests`: verifies refresh, busy state locking, silent cancel handling, error surfacing, and post-mount refresh using mocked protocols.

### Live Hardware Verification
On the connected `Seagate Backup Plus Drive` (`/dev/disk13s2`):
1. Install `ntfs-3g-mac` via Homebrew (`brew tap gromgit/homebrew-fuse && brew install ntfs-3g-mac`).
2. Confirm macFUSE FSKit extension status and test mounting `/dev/disk13s2` read-write via NTFS Magic.
3. Non-destructive write test: create a small temporary file `.ntfs-magic-verify.tmp`, read it back, delete it, and confirm clean unmount / remount.
