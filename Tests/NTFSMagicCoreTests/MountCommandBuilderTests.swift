import Foundation
import Testing
@testable import NTFSMagicCore

@Suite("MountCommandBuilder")
struct MountCommandBuilderTests {
    @Test("Validates device nodes and BSD names strictly")
    func validatesDeviceIdentifiers() {
        #expect(MountCommandBuilder.isValidDeviceNode("/dev/disk0") == true)
        #expect(MountCommandBuilder.isValidDeviceNode("/dev/disk13s2") == true)
        #expect(MountCommandBuilder.isValidDeviceNode("/dev/disk3s1s1") == true)

        #expect(MountCommandBuilder.isValidDeviceNode("disk13s2") == false)
        #expect(MountCommandBuilder.isValidDeviceNode("/dev/rdisk13s2") == false)
        #expect(MountCommandBuilder.isValidDeviceNode("/dev/disk13s2; rm -rf /") == false)
        #expect(MountCommandBuilder.isValidDeviceNode("/dev/disk13s2\n") == false)
        #expect(MountCommandBuilder.isValidDeviceNode("/dev/disk") == false)
        #expect(MountCommandBuilder.isValidDeviceNode("") == false)

        #expect(MountCommandBuilder.isValidBSDName("disk0") == true)
        #expect(MountCommandBuilder.isValidBSDName("disk13") == true)
        #expect(MountCommandBuilder.isValidBSDName("disk13s2") == true)
        #expect(MountCommandBuilder.isValidBSDName("disk3s1s1") == true)

        #expect(MountCommandBuilder.isValidBSDName("/dev/disk13") == false)
        #expect(MountCommandBuilder.isValidBSDName("disk13 && id") == false)
        #expect(MountCommandBuilder.isValidBSDName("disk13\n") == false)
        #expect(MountCommandBuilder.isValidBSDName("") == false)
    }

    @Test("Quotes strings safely using POSIX single-quote escaping")
    func quotesStringsSafely() {
        #expect(MountCommandBuilder.shellQuote("simple") == "'simple'")
        #expect(MountCommandBuilder.shellQuote("Seagate Backup Plus Drive") == "'Seagate Backup Plus Drive'")
        #expect(MountCommandBuilder.shellQuote("Alex's Drive") == "'Alex'\\''s Drive'")
        #expect(MountCommandBuilder.shellQuote("$(whoami) `id`") == "'$(whoami) `id`'")
        #expect(MountCommandBuilder.shellQuote("") == "''")
    }

    @Test("Sanitizes volume folder names against slashes, colons, and path traversal")
    func sanitizesVolumeFolderNames() {
        #expect(
            MountCommandBuilder.sanitizedVolumeFolderName("Seagate Backup Plus Drive", fallbackBSDName: "disk13s2")
                == "Seagate Backup Plus Drive"
        )
        #expect(
            MountCommandBuilder.sanitizedVolumeFolderName("Data/Backup:2026", fallbackBSDName: "disk13s2")
                == "DataBackup2026"
        )
        #expect(
            MountCommandBuilder.sanitizedVolumeFolderName(".", fallbackBSDName: "disk13s2")
                == "disk13s2"
        )
        #expect(
            MountCommandBuilder.sanitizedVolumeFolderName("..", fallbackBSDName: "disk13s2")
                == "disk13s2"
        )
        #expect(
            MountCommandBuilder.sanitizedVolumeFolderName("../../", fallbackBSDName: "disk13s2")
                == "disk13s2"
        )
        #expect(
            MountCommandBuilder.sanitizedVolumeFolderName("   /:  ", fallbackBSDName: "disk13s2")
                == "disk13s2"
        )
    }

    @Test("Builds exact ntfs-3g option strings per backend and never includes unsafe flags")
    func buildsBackendOptionsStrings() {
        let fskitOptions = MountCommandBuilder.ntfs3gOptionsString(
            volumeName: "Seagate Backup Plus Drive",
            options: MountOptions(backend: .macFUSEFSKit, windowsNames: true, noAppleDouble: true),
            uid: 501,
            gid: 20
        )
        #expect(
            fskitOptions
                == "backend=fskit,volname=Seagate Backup Plus Drive,local,noalerts,streams_interface=openxattr,noappledouble,windows_names"
        )
        #expect(!fskitOptions.contains("auto_xattr"))
        #expect(!fskitOptions.contains("remove_hiberfile"))
        #expect(!fskitOptions.contains("force"))

        let vfsOptions = MountCommandBuilder.ntfs3gOptionsString(
            volumeName: "Seagate",
            options: MountOptions(backend: .macFUSEVFS, windowsNames: false, noAppleDouble: true),
            uid: 501,
            gid: 20
        )
        #expect(vfsOptions == "volname=Seagate,uid=501,gid=20,local,auto_xattr,noappledouble")
        #expect(!vfsOptions.contains("backend=fskit"))
        #expect(!vfsOptions.contains("windows_names"))

        let fuseTOptions = MountCommandBuilder.ntfs3gOptionsString(
            volumeName: "Seagate",
            options: MountOptions(backend: .fuseT, windowsNames: false, noAppleDouble: false),
            uid: 501,
            gid: 20
        )
        #expect(fuseTOptions == "volname=Seagate,uid=501,gid=20,auto_xattr")
        #expect(!fuseTOptions.contains("backend=fskit"))
        #expect(!fuseTOptions.contains("local"))

        // Prevent option injection via commas in volume name
        let injectedOptions = MountCommandBuilder.ntfs3gOptionsString(
            volumeName: "Drive,remove_hiberfile",
            options: MountOptions(backend: .macFUSEFSKit),
            uid: 501,
            gid: 20
        )
        #expect(!injectedOptions.contains(",remove_hiberfile"))
    }

    @Test("Builds elevated read-write script for mounted volume with unmount, mkdir, rmdir cleanup, and ntfs-3g")
    func buildsElevatedReadWriteScriptForMountedVolume() throws {
        let volume = NTFSVolume(
            bsdName: "disk13s2",
            deviceNode: "/dev/disk13s2",
            parentWholeDisk: "disk13",
            volumeName: "Alex's Drive",
            mountPoint: "/Volumes/Alex's Drive",
            mountState: .readOnly,
            totalBytes: 4_000_000_000_000
        )

        let script = try MountCommandBuilder.buildElevatedReadWriteScript(
            volume: volume,
            ntfs3gPath: "/opt/homebrew/bin/ntfs-3g",
            options: MountOptions(backend: .macFUSEFSKit, windowsNames: true, noAppleDouble: true),
            uid: 501,
            gid: 20,
            existingEntriesAtVolumes: ["Alex's Drive"]
        )

        #expect(script.contains("/usr/sbin/diskutil unmount '/dev/disk13s2' || /sbin/umount '/Volumes/Alex'\\''s Drive'"))
        #expect(script.contains("/bin/mkdir -p '/Volumes/Alex'\\''s Drive'"))
        #expect(script.contains("'/opt/homebrew/bin/ntfs-3g' -o 'backend=fskit,volname=Alex'\\''s Drive,local,noalerts,streams_interface=openxattr,noappledouble,windows_names' '/dev/disk13s2' '/Volumes/Alex'\\''s Drive'"))
        #expect(script.contains("/bin/rmdir '/Volumes/Alex'\\''s Drive'"))
        #expect(!script.contains("remove_hiberfile"))
        #expect(!script.contains(",force"))
    }

    @Test("Avoids mount point collisions for unmounted volumes when unrelated /Volumes entries exist")
    func resolvesNonCollidingMountPoint() throws {
        let volume = NTFSVolume(
            bsdName: "disk13s2",
            deviceNode: "/dev/disk13s2",
            parentWholeDisk: "disk13",
            volumeName: "Seagate",
            mountPoint: nil,
            mountState: .unmounted,
            totalBytes: 1_000_000_000_000
        )

        let script = try MountCommandBuilder.buildElevatedReadWriteScript(
            volume: volume,
            ntfs3gPath: "/opt/homebrew/bin/ntfs-3g",
            options: MountOptions(),
            uid: 501,
            gid: 20,
            existingEntriesAtVolumes: ["Seagate", "Seagate 1"]
        )

        #expect(!script.contains("diskutil unmount"))
        #expect(script.contains("/bin/mkdir -p '/Volumes/Seagate 2'"))
        #expect(script.contains("'/Volumes/Seagate 2'"))
        #expect(script.contains("/bin/rmdir '/Volumes/Seagate 2'"))
    }

    @Test("Rejects invalid device nodes and BSD names across script builders")
    func rejectsInvalidIdentifiers() {
        let unsafeVolume = NTFSVolume(
            bsdName: "disk13s2;id",
            deviceNode: "/dev/disk13s2;id",
            parentWholeDisk: "disk13",
            volumeName: "Unsafe",
            mountState: .unmounted,
            totalBytes: 100
        )

        #expect(throws: MountError.invalidDeviceIdentifier("/dev/disk13s2;id")) {
            _ = try MountCommandBuilder.buildElevatedReadWriteScript(
                volume: unsafeVolume,
                ntfs3gPath: "/opt/homebrew/bin/ntfs-3g",
                options: MountOptions(),
                uid: 501,
                gid: 20
            )
        }

        #expect(throws: MountError.invalidDeviceIdentifier("disk13s2")) {
            _ = try MountCommandBuilder.buildElevatedUnmountScript(
                deviceNode: "disk13s2",
                mountPoint: nil
            )
        }

        #expect(throws: MountError.invalidDeviceIdentifier("/dev/disk13")) {
            _ = try MountCommandBuilder.buildElevatedEjectScript(
                parentWholeDisk: "/dev/disk13",
                mountPoint: nil
            )
        }
    }

    @Test("Builds elevated unmount, eject, and AppleScript admin invocation strings")
    func buildsUnmountEjectAndAppleScript() throws {
        let unmountScript = try MountCommandBuilder.buildElevatedUnmountScript(
            deviceNode: "/dev/disk13s2",
            mountPoint: "/Volumes/Seagate Backup Plus Drive"
        )
        #expect(unmountScript.contains("/usr/sbin/diskutil unmount '/dev/disk13s2' || /sbin/umount '/Volumes/Seagate Backup Plus Drive'"))

        let ejectScript = try MountCommandBuilder.buildElevatedEjectScript(
            parentWholeDisk: "disk13",
            mountPoint: "/Volumes/Seagate Backup Plus Drive"
        )
        #expect(ejectScript.contains("/sbin/umount '/Volumes/Seagate Backup Plus Drive'"))
        #expect(ejectScript.contains("/usr/sbin/diskutil eject 'disk13'"))

        let appleScript = MountCommandBuilder.buildAppleScriptAdminInvocation(
            shellScript: "set -e\necho \"hello\" '\\''"
        )
        #expect(
            appleScript
                == "do shell script \"set -e\\necho \\\"hello\\\" '\\\\''\" with administrator privileges"
        )
    }

    @Test("Builds dirty-volume recovery script with ntfsfix -d, remove_hiberfile, and RO restore on failure")
    func buildsDirtyRecoveryAndRestoreScript() throws {
        let volume = NTFSVolume(
            bsdName: "disk13s2",
            deviceNode: "/dev/disk13s2",
            parentWholeDisk: "disk13",
            volumeName: "Seagate Backup Plus Drive",
            mountPoint: "/Volumes/Seagate Backup Plus Drive",
            mountState: .readOnly,
            totalBytes: 4_000_650_883_072
        )

        let defaultScript = try MountCommandBuilder.buildElevatedReadWriteScript(
            volume: volume,
            ntfs3gPath: "/opt/homebrew/bin/ntfs-3g",
            options: MountOptions(),
            uid: 501,
            gid: 20
        )
        #expect(!defaultScript.contains("ntfsfix"))
        #expect(!defaultScript.contains("remove_hiberfile"))
        #expect(defaultScript.contains("/usr/sbin/diskutil mount '/dev/disk13s2' >/dev/null 2>&1 || true"))

        let recoveryScript = try MountCommandBuilder.buildElevatedReadWriteScript(
            volume: volume,
            ntfs3gPath: "/opt/homebrew/bin/ntfs-3g",
            options: MountOptions(),
            uid: 501,
            gid: 20,
            recoverDirtyVolume: true
        )
        #expect(recoveryScript.contains("'/opt/homebrew/bin/ntfsfix' -d '/dev/disk13s2'"))
        #expect(recoveryScript.contains("remove_hiberfile,recover"))

        let targetMountPoint = MountCommandBuilder.resolveTargetMountPoint(
            for: volume,
            existingEntriesAtVolumes: ["Seagate Backup Plus Drive"]
        )
        #expect(targetMountPoint == "/Volumes/Seagate Backup Plus Drive")

        let fdmountArgs = try MountCommandBuilder.buildFDMountArguments(
            volume: volume,
            ntfs3gPath: "/Applications/NTFSMagic.app/Contents/MacOS/ntfs-3g-fskit",
            targetMountPoint: targetMountPoint,
            options: MountOptions(backend: .macFUSEFSKit),
            uid: 501,
            gid: 20,
            recoverDirtyVolume: true,
            ntfsfixPath: "/opt/homebrew/bin/ntfsfix"
        )
        #expect(fdmountArgs.prefix(5) == [
            "501",
            "20",
            "/Applications/NTFSMagic.app/Contents/MacOS/ntfs-3g-fskit",
            "/dev/disk13s2",
            "/Volumes/Seagate Backup Plus Drive"
        ])
        #expect(fdmountArgs.contains("--was-mounted"))
        #expect(fdmountArgs.contains("--recover"))
        #expect(fdmountArgs.contains("--ntfsfix"))
        #expect(fdmountArgs.contains("/opt/homebrew/bin/ntfsfix"))
    }
}
